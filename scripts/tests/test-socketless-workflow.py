from pathlib import Path

w = Path(".gitea/workflows/ci.yml").read_text()
assert "pull_request:" not in w
assert "pull_request_target:" not in w
assert "richertunes-pc35" in w
adapter = Path("scripts/ci/export-lidarr-host.sh").read_text()
assert "\"$tmp/crane\" export" in adapter
assert "sha256sum -c" in adapter
assert "docker ps" not in w
assert "verify-local.ps1 -SkipExtract" in w
assert Path("scripts/ci/lidarr-host-sha256.txt").is_file()
print("socketless workflow contract passed")
