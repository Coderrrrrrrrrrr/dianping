. (Join-Path $PSScriptRoot 'ssh-common.ps1')
$r = Invoke-Remote -Command 'docker logs --tail 60 xiaozhong 2>&1 | grep -v "GET /api\|POST /api\|HTTP/1.1" | tail -40; echo ---ENV---; grep -E "^XZ_AI" /opt/xiaozhong/.env | sed -E "s/(KEY=)(.{8}).*/\1\2****/"' -Label 'logs'
Write-Output $r
