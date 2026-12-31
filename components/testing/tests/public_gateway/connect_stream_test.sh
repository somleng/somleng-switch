#!/bin/sh

## High level overview of this test
# 1. UAC initates call to public gateway (destination 2222)
# 2. Public Gateway forwards call to the media server
# 3. Fake client running on switch app retuns a mock <Connect> verb containing
#    the WebSockets server running in this container followed by a <Play> verb pointing to a media file
#    also on this container
# 4. UAC scenario plays audio (caller's audio)
# 5. WebSockets server receives audio via mod_twilio_stream
# 6. UAC sends DTMF Tone
# 7. WebSockets server receives DTMF Tone
# 8. WebSockets sends a mark while nothing is buffered, then the audio received in step 5
#    followed by a second mark.
# 9. Media server echoes the first mark straight away and plays back the audio to the UAC
# 10. Media server sends back the second mark when it's done playing
# 11. Websockets server closes stream
# 12. Event is detected by switch app and falls though to the next Verb <Play>
# 13. Play URL is downloaded and played back to UAC
# 14. Switch app has no more TwiML verbs to process and hangs up the call sending a Bye

# Assertions
# 1. RTP is extracted from tcpdump
# 2. RTP is converted into a wav audio file
# 3. The Caller's audio and DTMF tone (steps 4 & 5 from above) is removed
# 4. The audio from the websockets server (played back to the callee in step 9) is extracted
# 5. The audio from the <Play> verb (step 13) is extracted
# 6. Assert the checksums of the audio
# 7. Assert the mark sent on an empty buffer was echoed, ahead of the one behind the audio

set -e

current_dir=$(dirname "$(readlink -f "$0")")
source $current_dir/support/test_helpers.sh
source $current_dir/../support/test_helpers.sh

scenario=$current_dir/../../scenarios/uac_connect.xml
artifacts_dir=connect_stream_test_files

media_server="$(dig +short freeswitch | head -n 1)"
if [ -z "$media_server" ]; then
    echo "ERROR: Could not resolve freeswitch IP"
    exit 1
fi

reset_opensips_db
create_load_balancer_entry "gw" "5060"
create_address_entry $(hostname -i)
reload_opensips_tables

rm -rf $artifacts_dir
mkdir -p $artifacts_dir

# start tcpdump in background
nohup tcpdump -Xvv -i eth0 -s0 -w $artifacts_dir/uac_connect.pcap &
tcpdump_pid=$!

ws_server_log=/testing/test-server.log
ws_server_log_start=$(($(wc -l < $ws_server_log) + 1))

clear_sipp_log_file "$scenario"
sipp -sf $scenario public_gateway:5060 -key username "+855715100850" -s 2222 -m 1 -trace_msg > /dev/null

reset_opensips_db

# kill tcpdump
kill $tcpdump_pid
wait $tcpdump_pid 2>/dev/null || true

# extract RTP from PCAP
tshark -n -r $artifacts_dir/uac_connect.pcap -2 -R rtp -T fields -e rtp.payload | tr -d '\n',':' | xxd -r -p > $artifacts_dir/uac_connect.rtp
# Convert RTP to wav
sox -t al -r 8000 -c 1 $artifacts_dir/uac_connect.rtp $artifacts_dir/uac_connect_full_audio.wav
# Cut the audio from the ws server
ffmpeg -y -i $artifacts_dir/uac_connect_full_audio.wav -ss 8.5 -to 12 $artifacts_dir/uac_connect_ws_server_audio.wav 2> /dev/null
# Remove silence
ffmpeg -y -i $artifacts_dir/uac_connect_ws_server_audio.wav -af silenceremove=1:0:-30dB,areverse,silenceremove=1:0:-30dB,areverse $artifacts_dir/uac_connect_trimmed_ws_server_audio.wav 2> /dev/null
# Cut the play verb audio
ffmpeg -y -i $artifacts_dir/uac_connect_full_audio.wav -ss 12.2 $artifacts_dir/uac_connect_play_verb_audio.wav 2> /dev/null
# Remove silence
ffmpeg -y -i $artifacts_dir/uac_connect_play_verb_audio.wav -af silenceremove=1:0:-30dB,areverse,silenceremove=1:0:-30dB,areverse $artifacts_dir/uac_connect_trimmed_play_verb_audio.wav 2> /dev/null

ws_server_audio_md5=$(sox $artifacts_dir/uac_connect_trimmed_ws_server_audio.wav -t raw - | md5sum | head -c 32)
play_verb_audio_md5=$(sox $artifacts_dir/uac_connect_trimmed_play_verb_audio.wav -t raw - | md5sum | head -c 32)
expected_audio_md5="621a966f6858cdeb3d3cee4aef58728c"

echo "Actual ws_server_audio_md5: $ws_server_audio_md5"
echo "Actual play_verb_audio_md5: $play_verb_audio_md5"
echo "Expected audio_md5: $expected_audio_md5"

if [[ "$ws_server_audio_md5" != "$expected_audio_md5" ]]; then
	exit 1
fi

if [[ "$play_verb_audio_md5" != "$expected_audio_md5" ]]; then
	exit 1
fi

marks_echoed=$(tail -n +$ws_server_log_start $ws_server_log | sed -n 's/.*Mark echoed: //p' | tr '\n' ' ')
echo "Marks echoed: $marks_echoed"

if [[ "$marks_echoed" != "start audio " ]]; then
	exit 1
fi

log_file=$(find_sipp_log_file $scenario)
if ! assert_in_file "$log_file" "c=IN IP4 $media_server"; then
    echo "ERROR: Expected 'c=IN IP4 $media_server' in $log_file"
    grep "c=IN IP4" "$log_file" || true
    exit 1
fi
