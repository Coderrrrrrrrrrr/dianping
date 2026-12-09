#!/bin/bash
docker logs --since 10m xiaozhong 2>&1 | grep -v -E 'GET /api|POST /api/(auth|shops|reviews|baidu)|HTTP/1.1" 2' | grep -B2 -A30 -i 'traceback\|Error' | tail -60
