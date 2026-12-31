# syntax=docker/dockerfile:1

FROM public.ecr.aws/docker/library/debian:bookworm-slim AS freeswitch-build

ENV DEBIAN_FRONTEND=noninteractive

# Install core build dependencies for FreeSWITCH + custom modules
RUN apt-get update && apt-get install --no-install-recommends -yq \
    autoconf automake build-essential ca-certificates cmake curl g++ gcc git \
    libcurl4-openssl-dev libdb-dev libedit-dev libexpat1-dev libflite1 flite-dev \
    libldns-dev liblua5.3-dev libminiupnpc-dev libmp3lame-dev libmpg123-dev libnatpmp-dev libopus-dev \
    libpcre2-dev libpcre3 libpcre3-dev libshout3-dev libsndfile1-dev libspeex-dev \
    libspeexdsp-dev libsqlite3-dev libsrtp2-dev libssl-dev libtiff-dev libtool libtool-bin \
    libuuid1 uuid-dev make nasm pkg-config unixodbc-dev zlib1g-dev \
    && rm -rf /var/lib/apt/lists/*

# 1. Build sofia-sip (required by mod_sofia)
WORKDIR /usr/src
RUN git clone --depth 1 https://github.com/freeswitch/sofia-sip.git && \
    cd sofia-sip && \
    ./bootstrap.sh && \
    ./configure --prefix=/usr && \
    make -j$(nproc) && \
    make install && \
    ldconfig

# 2. Build spandsp (required by FreeSWITCH core & mod_spandsp)
WORKDIR /usr/src
RUN git clone --depth 1 https://github.com/freeswitch/spandsp.git && \
    cd spandsp && \
    ./bootstrap.sh && \
    ./configure --prefix=/usr && \
    make -j$(nproc) && \
    make install && \
    ldconfig

# 3. Build FreeSWITCH from source (resolves latest tag in the given series)
ARG FREESWITCH_SERIES=v1.11
WORKDIR /usr/src
RUN LATEST_TAG=$(git ls-remote --tags --refs https://github.com/signalwire/freeswitch.git "refs/tags/${FREESWITCH_SERIES}.*" \
      | awk -F/ '{print $NF}' \
      | sort -V \
      | tail -n 1) && \
    echo "Cloning FreeSWITCH ${LATEST_TAG}" && \
    git clone --depth 1 -b "${LATEST_TAG}" https://github.com/signalwire/freeswitch.git

WORKDIR /usr/src/freeswitch
# Enable only the modules your Dockerfile previously installed via apt
RUN ./bootstrap.sh -j && \
    sed -i 's/^#\(applications\/mod_http_cache\)/\1/' modules.conf && \
    sed -i 's/^#\(applications\/mod_httapi\)/\1/' modules.conf && \
    sed -i 's/^#\(asr_tts\/mod_flite\)/\1/' modules.conf && \
    sed -i 's/^#\(asr_tts\/mod_tts_commandline\)/\1/' modules.conf && \
    sed -i 's/^#\(formats\/mod_shout\)/\1/' modules.conf && \
    sed -i 's/^#\(languages\/mod_lua\)/\1/' modules.conf && \
    sed -i 's/^#\(event_handlers\/mod_json_cdr\)/\1/' modules.conf && \
    sed -i 's/^#\(applications\/mod_curl\)/\1/' modules.conf && \
    sed -i 's/^applications\/mod_signalwire/#applications\/mod_signalwire/' modules.conf && \
    sed -i 's/^endpoints\/mod_verto/#endpoints\/mod_verto/' modules.conf && \
    sed -i 's/^applications\/mod_av/#applications\/mod_av/' modules.conf && \
    sed -i 's/^databases\/mod_pgsql/#databases\/mod_pgsql/' modules.conf && \
    ./configure \
      --prefix=/usr \
      --sysconfdir=/etc \
      --localstatedir=/var \
      --with-rundir=/var/run/freeswitch \
      --with-logfiledir=/var/log/freeswitch \
      --with-cachedir=/var/cache/freeswitch \
      --with-dbdir=/var/lib/freeswitch/db \
      --with-modinstdir=/usr/lib/freeswitch/mod \
      --with-scriptdir=/usr/share/freeswitch/scripts \
      --with-soundsdir=/usr/share/freeswitch/sounds \
      --with-recordingsdir=/var/lib/freeswitch/recordings \
      --with-storagedir=/var/lib/freeswitch/storage \
      --enable-core-libedit-support && \
    make -j$(nproc) && \
    make install && \
    ldconfig

# 4. Build your custom modules (mod_twilio_stream, mod_ssml, mod_rayo, mod_bcg729)
COPY src/mod/mod_twilio_stream /usr/src/mod_twilio_stream
RUN mkdir -p /usr/src/mod_twilio_stream/build && \
    cd /usr/src/mod_twilio_stream/build && \
    cmake -DINSTALL_MOD_DIR=/usr/lib/freeswitch/mod .. && \
    make -j$(nproc) && \
    make install

WORKDIR /usr/src
RUN git clone https://github.com/freeswitch/mod_ssml.git -b main && \
    cd mod_ssml && \
    ./bootstrap.sh && \
    ./configure --prefix=/usr && \
    make -j$(nproc) && \
    make install

WORKDIR /usr/src
RUN git clone https://github.com/freeswitch/mod_rayo.git -b main
COPY src/mod/mod_rayo/mod_rayo.patch /usr/src/mod_rayo/mod_rayo.patch
RUN cd /usr/src/mod_rayo && \
    git apply mod_rayo.patch && \
    ./bootstrap.sh && \
    ./configure --prefix=/usr && \
    make -j$(nproc) && \
    make install

WORKDIR /usr/src
RUN git clone https://github.com/xadhoom/mod_bcg729 && \
    cd mod_bcg729 && \
    make -j$(nproc) && \
    make install

RUN mkdir -p /out/lib && \
    cp -a /usr/lib/libfreeswitch.so* /out/lib/ && \
    cp -a /usr/lib/libsofia-sip-ua.so* /out/lib/ && \
    cp -a /usr/lib/*/libspandsp.so* /out/lib/ 2>/dev/null || \
    cp -a /usr/lib/libspandsp.so* /out/lib/

FROM public.ecr.aws/aws-cli/aws-cli AS aws-cli

FROM public.ecr.aws/docker/library/debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive

# Install runtime libraries only
RUN apt-get update && apt-get install --no-install-recommends -yq \
    ca-certificates curl ffmpeg jq libcurl4 libedit2 libexpat1 libflite1 \
    libldns3 liblua5.3-0 libminiupnpc17 libmp3lame0 libmpg123-0 libnatpmp1 libodbc2 libopus0 libpcre2-8-0 libpcre3 \
    libshout3 libsndfile1 libspeex1 libspeexdsp1 libsqlite3-0 libsrtp2-1 libssl3 \
    libtiff6 libuuid1 lua-cjson lua-socket netcat-traditional sipsak zlib1g \
    && rm -rf /var/lib/apt/lists/*

# Create freeswitch user/group to match package install expectations
RUN groupadd -r freeswitch || true && \
    useradd -r -g daemon -G freeswitch -d /var/lib/freeswitch -s /usr/sbin/nologin freeswitch || true && \
    mkdir -p /etc/freeswitch /var/log/freeswitch /var/run/freeswitch /var/cache/freeswitch/storage /var/cache/freeswitch/tts_cache /var/lib/freeswitch/db

# Copy compiled FreeSWITCH binaries, libs, and custom modules from build stage
COPY --from=freeswitch-build /usr/bin/freeswitch /usr/bin/fs_cli /usr/bin/
COPY --from=freeswitch-build /out/lib/ /usr/lib/
COPY --from=freeswitch-build /usr/lib/freeswitch/mod/ /usr/lib/freeswitch/mod/

# Copy the Freeswitch configuration, scripts, and bin files
COPY --link conf/ /etc/freeswitch
COPY --link scripts /usr/share/freeswitch/scripts
COPY --link bin/ /usr/local/bin/

RUN chown -R freeswitch:daemon /etc/freeswitch && \
    touch /var/log/freeswitch/freeswitch.log && \
    chown -R freeswitch:freeswitch /var/log/freeswitch /var/run/freeswitch /var/cache/freeswitch /var/lib/freeswitch

COPY --link --from=aws-cli /usr/local/aws-cli/ /usr/local/aws-cli/
COPY --link --from=aws-cli /usr/local/bin/ /usr/local/bin
COPY --link docker-entrypoint.sh /docker-entrypoint.sh

RUN ldconfig && \
    ldd /usr/bin/freeswitch && \
    (ldd /usr/bin/freeswitch | grep -q "not found" && exit 1 || true)

EXPOSE 5060/udp
EXPOSE 5080/udp
EXPOSE 5222/tcp
EXPOSE 8021/tcp

HEALTHCHECK --interval=10s --timeout=5s --retries=10 CMD /usr/local/bin/healthcheck

ENV FS_CACHE_DIRECTORY="/var/cache"
ENV FS_LOG_DIRECTORY="/var/log/freeswitch"
ENV FS_STORAGE_DIRECTORY="$FS_CACHE_DIRECTORY/freeswitch/storage"
ENV FS_TTS_CACHE_DIRECTORY="$FS_CACHE_DIRECTORY/freeswitch/tts_cache"
ENV FS_MOD_RAYO_MAX_IDLE_SECS="300"
ENV FS_LOG_LEVEL="info"
ENV MOD_TWILIO_STREAM_SUBPROTOCOL_NAME="audio.somleng.org"
ENV MOD_TWILIO_STREAM_MIN_BUFFER_MILISECS="500"

ENTRYPOINT ["/docker-entrypoint.sh"]
CMD ["freeswitch"]
