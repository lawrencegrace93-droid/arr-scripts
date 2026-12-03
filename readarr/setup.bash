#!/usr/bin/with-contenv bash
echo "************ install and update packages ************"
apk add -U --update --no-cache \
  jq \
  py3-pip \
  ffmpeg
# remove apk xq (XML pretty-printer), it conflicts with the xq entry point provided by the python yq package (issue #413)
apk del xq &>/dev/null || true
echo "************ install python packages ************"
pip install --upgrade --no-cache-dir -U --break-system-packages yq
# ensure the xq entry point from the python yq package is available (issue #413)
if ! command -v xq &>/dev/null; then
  echo "************ reinstall yq to restore the xq entry point ************"
  pip install --no-cache-dir --break-system-packages --force-reinstall --no-deps yq
fi

mkdir -p /custom-services.d
echo "Download AutoConfig service..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/readarr/AutoConfig.bash -o /custom-services.d/AutoConfig
echo "Done"

echo "Download QueueCleaner service..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/universal/services/QueueCleaner -o /custom-services.d/QueueCleaner
echo "Done"

mkdir -p /config/extended
echo "Download Script Functions..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/universal/functions.bash -o /config/extended/functions
echo "Done"

echo "Download PlexNotify script..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/readarr/PlexNotify.bash -o /config/extended/PlexNotify.bash 
echo "Done"

echo "Download combine script..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/readarr/combine.bash -o /config/extended/combine.bash 
echo "Done"

echo "Download AutoConfig config..."
curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/readarr/AutoConfig.json -o /config/extended/AutoConfig.json
echo "Done"

chmod 777 -R /config/extended

if [ ! -f /config/extended.conf ]; then
	echo "Download Extended config..."
	curl https://raw.githubusercontent.com/lawrencegrace93-droid/arr-scripts/main/readarr/extended.conf -o /config/extended.conf
	chmod 777 /config/extended.conf
	echo "Done"
fi

if [ -f /custom-services.d/scripts_init.bash ]; then
   # user misconfiguration detected, sleeping...
   sleep infinity
fi
exit
