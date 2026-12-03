#!/usr/bin/with-contenv bash
scriptVersion="1.5.0"
SMA_PATH="/usr/local/sma"

# Packages are only installed when the setup version changes, but scripts and
# configs further below are (re)downloaded on every container start so that
# script updates are picked up automatically
installPackages="true"
if [ -f /config/setup_version.txt ]; then
  source /config/setup_version.txt
  if [ "$scriptVersion" == "${setupversion:-}" ]; then
    if apk --no-cache list | grep installed | grep opus-tools | read; then
      echo "Package installation was previously completed, skipping..."
      installPackages="false"
    fi
  fi
fi

set -euo pipefail

PipInstall () {
  # uv is not packaged on older alpine releases, fall back to pip when missing
  if command -v uv &>/dev/null; then
    uv pip install --system --no-cache-dir --break-system-packages "$@"
  else
    pip install --no-cache-dir --break-system-packages "$@"
  fi
}

PipReinstall () {
  if command -v uv &>/dev/null; then
    uv pip install --system --no-cache-dir --break-system-packages --reinstall "$@"
  else
    pip install --no-cache-dir --break-system-packages --force-reinstall "$@"
  fi
}

InstallPackages () {
installFailed="false"
echo "*** install packages ***"
apk add -U --upgrade --no-cache \
  tidyhtml \
  musl-locales \
  musl-locales-lang \
  flac \
  jq \
  git \
  gcc \
  ffmpeg \
  imagemagick \
  opus-tools \
  opustags \
  python3-dev \
  libc-dev \
  py3-pip \
  parallel \
  npm || installFailed="true"
# installed separately because it is not packaged on older alpine releases, python packages install via pip instead
apk add -U --no-cache uv || echo "*** uv is not available on this image, python packages will be installed with pip ***"
# remove apk xq (XML pretty-printer), it conflicts with the xq entry point provided by the python yq package (issue #413)
apk del xq &>/dev/null || true
echo "*** install freyr client ***"
# not fatal so that the remaining packages still install, freyr is only used for
# deezer downloads when no ARL token is configured (deemix is used otherwise)
if ! apk add --no-cache -X http://dl-cdn.alpinelinux.org/alpine/edge/testing atomicparsley; then
  echo "WARNING :: atomicparsley installation from alpine edge/testing failed..."
fi
freyrInstalled="false"
for freyrAttempt in 1 2; do
  # the python check is skipped because the youtube-dl-exec preinstall gate requires python3 >= 3.11, yt-dlp is installed via pip instead
  if YOUTUBE_DL_SKIP_PYTHON_CHECK=1 npm install -g miraclx/freyr-js; then
    freyrInstalled="true"
    break
  fi
  echo "WARNING :: freyr client install attempt $freyrAttempt failed..."
done
if [ "$freyrInstalled" == "true" ]; then
  echo "Done"
else
  echo "WARNING :: freyr client installation failed, freyr (ARL token-less) deezer downloads will be unavailable..."
  echo "WARNING :: node $(node --version 2>/dev/null || echo 'missing') / npm $(npm --version 2>/dev/null || echo 'missing')"
fi
echo "*** install python packages ***"
PipInstall -U \
  jellyfish \
  beautifulsoup4 \
  yt-dlp \
  beets \
  yq \
  pyxDamerauLevenshtein \
  pyacoustid \
  requests \
  colorama \
  python-telegram-bot \
  pylast \
  mutagen \
  r128gain \
  tidal-dl \
  deemix \
  langdetect \
  apprise || installFailed="true"

# ensure the xq entry point from the python yq package is available (issue #413)
if ! command -v xq &>/dev/null; then
  echo "*** reinstall yq to restore the xq entry point ***"
  PipReinstall yq || installFailed="true"
fi

# ensure pyxDamerauLevenshtein is importable, it is required by the Audio service for title matching
if ! python3 -c "import pyxdameraulevenshtein" &>/dev/null; then
  echo "*** pyxDamerauLevenshtein missing, retrying individual install ***"
  PipInstall pyxDamerauLevenshtein || installFailed="true"
fi

echo "************ setup SMA ************"
if [ -d "${SMA_PATH}"  ]; then
  rm -rf "${SMA_PATH}"
fi
echo "************ download repo ************" && \
git clone --depth 1 https://github.com/mdhiggins/sickbeard_mp4_automator.git ${SMA_PATH} && \
echo "************ create logging file ************" && \
touch ${SMA_PATH}/config/sma.log && \
chgrp users ${SMA_PATH}/config/sma.log && \
chmod g+w ${SMA_PATH}/config/sma.log && \
echo "************ install pip dependencies ************" && \
PipInstall -r ${SMA_PATH}/setup/requirements.txt || installFailed="true"

[ "$installFailed" == "false" ]
}

if [ "$installPackages" == "true" ]; then
  if InstallPackages; then
    # only mark the setup version completed after a successful installation
    echo "setupversion=$scriptVersion" > /config/setup_version.txt
  else
    echo "Package installation failed, it will be retried on next container start..."
  fi
fi

mkdir -p /custom-services.d/python /config/extended

downloadList=(
  'echo "Download QueueCleaner service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/universal/services/QueueCleaner -o /custom-services.d/QueueCleaner && echo "Done"'
  'echo "Download AutoConfig service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/AutoConfig.service.bash -o /custom-services.d/AutoConfig && echo "Done"'
  'echo "Download Video service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/Video.service.bash -o /custom-services.d/Video && echo "Done"'
  'echo "Download Tidal Video Downloader service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/TidalVideoDownloader.bash -o /custom-services.d/TidalVideoDownloader && echo "Done"'
  'echo "Download Audio service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/Audio.service.bash -o /custom-services.d/Audio && echo "Done"'
  'echo "Download AutoArtistAdder service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/AutoArtistAdder.bash -o /custom-services.d/AutoArtistAdder && echo "Done"'
  'echo "Download UnmappedFilesCleaner service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/UnmappedFilesCleaner.bash -o /custom-services.d/UnmappedFilesCleaner && echo "Done"'
  'echo "Download ARLChecker service..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/python/ARLChecker.py -o /custom-services.d/python/ARLChecker.py && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/ARLChecker -o /custom-services.d/ARLChecker && echo "Done"'
  'echo "Download Script Functions..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/universal/functions.bash -o /config/extended/functions && echo "Done"'
  'echo "Download PlexNotify script..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/PlexNotify.bash -o /config/extended/PlexNotify.bash  && echo "Done"'
  'echo "Download SMA config..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/sma.ini -o /config/extended/sma.ini  && echo "Done"'
  'echo "Download LyricExtractor script..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/LyricExtractor.bash -o /config/extended/LyricExtractor.bash && echo "Done"'
  'echo "Download ArtworkExtractor script..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/ArtworkExtractor.bash -o /config/extended/ArtworkExtractor.bash && echo "Done"'
  'echo "Download Beets Tagger script..." && curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/BeetsTagger.bash -o /config/extended/BeetsTagger.bash && echo "Done"'
)

# parallel may be unavailable or broken when the package installation failed, fall back to sequential downloads
mkdir -p "${TMPDIR:-/tmp}"
if command -v parallel &>/dev/null && parallel ::: "${downloadList[@]}"; then
  :
else
  echo "parallel downloads unavailable, downloading sequentially..."
  for downloadCommand in "${downloadList[@]}"; do
    bash -c "$downloadCommand"
  done
fi


if [ ! -f /config/extended/beets-config.yaml ]; then
	echo "Download Beets config..."
	curl -sfL "https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/beets-config.yaml" -o /config/extended/beets-config.yaml
	echo "Done"
fi

if [ ! -f /config/extended/beets-config-lidarr.yaml ]; then
	echo "Download Beets lidarr config..."
	curl -sfL "https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/beets-config-lidarr.yaml" -o /config/extended/beets-config-lidarr.yaml
	echo "Done"
fi

if [ ! -f /config/extended/deemix_config.json ]; then
  echo "Download Deemix config..."
  curl -sfL "https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/deemix_config.json" -o /config/extended/deemix_config.json
  echo "Done"
fi

if [ ! -f /config/extended/tidal-dl.json ]; then
  echo "Download Tidal config..."
  curl -sfL "https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/tidal-dl.json" -o /config/extended/tidal-dl.json
  echo "Done"
fi

if [ ! -f /config/extended/beets-genre-whitelist.txt ]; then
	echo "Download beets-genre-whitelist.txt..."
	curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/beets-genre-whitelist.txt -o /config/extended/beets-genre-whitelist.txt
	echo "Done"
fi

if [ ! -f /config/extended.conf ]; then
	echo "Download Extended config..."
	curl -sfL https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/lidarr/extended.conf -o /config/extended.conf
	chmod 777 /config/extended.conf
	echo "Done"
fi

chmod 777 -R /config/extended
chmod 777 -R /root

if [ -f /custom-services.d/scripts_init.bash ]; then
   # user misconfiguration detected, sleeping...
   sleep infinity
fi
exit
