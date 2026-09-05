#!/bin/sh
set -eu

install -d -m 0700 /tmp/haproxy
cat /run/secrets/VLLM_SSL_FULLCHAIN /run/secrets/VLLM_SSL_KEY \
    > /tmp/haproxy/sglang.pem
chmod 0600 /tmp/haproxy/sglang.pem

exec haproxy -W -db -f /usr/local/etc/haproxy/haproxy.cfg
