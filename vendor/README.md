# Offline vendor assets for Server Manager Pro
#
# vendor/images/
#   teddysun-xray-latest.tar   -> docker load -i ...
#   alpine-3.20.tar            -> used by DNS docker ping
#
# vendor/docker-deb/
#   *.deb  (Ubuntu 22.04 jammy amd64 docker-ce bundle)
#   Install with: dpkg -i *.deb  (or via smp docker install-offline)
#
# Refresh on a machine with network:
#   docker pull teddysun/xray:latest
#   docker save teddysun/xray:latest -o vendor/images/teddysun-xray-latest.tar
#   cd vendor/docker-deb && apt-get download docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
