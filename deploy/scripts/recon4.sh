#!/bin/bash
echo "=== github reachability ==="; curl -sS -m 10 -o /dev/null -w "github.com -> %{http_code} (%{time_total}s)\n" https://github.com/ || echo "github unreachable"
curl -sS -m 10 -o /dev/null -w "astral.sh -> %{http_code}\n" https://astral.sh/uv/install.sh || echo "astral unreachable"
curl -sS -m 10 -o /dev/null -w "gh-proxy -> %{http_code}\n" https://gh-proxy.com/ || echo "gh-proxy unreachable"
echo "=== system pythons ==="
for b in /usr/bin/python3 /usr/bin/python2 /usr/local/python310/bin/python3; do
  [ -x "$b" ] && echo "$b: $($b --version 2>&1) ssl=$($b -c 'import ssl;print("yes")' 2>/dev/null || echo no)"
done
ls /usr/local/ | grep -i python
ls /www/server/panel/pyenv/bin/ 2>/dev/null | head -5; /www/server/panel/pyenv/bin/python3 --version 2>&1; /www/server/panel/pyenv/bin/python3 -c 'import ssl; print("bt-pyenv ssl ok")' 2>&1
echo "=== bt panel python versions available ==="; ls /www/server/ | head -30
ls /www/server/pypython_evn 2>/dev/null | head; ls /www/server/python_manager 2>/dev/null | head
echo "=== docker ==="; docker info 2>/dev/null | grep -A6 -i 'Registry Mirrors' ; docker images --format '{{.Repository}}:{{.Tag}}' | head
echo "=== yum ==="; yum -q repolist 2>&1 | head -5
echo "=== openssl-devel / gcc ==="; rpm -q openssl-devel gcc 2>&1
echo "=== conda? ==="; ls /root/miniconda3/bin/python /opt/conda/bin/python 2>/dev/null
