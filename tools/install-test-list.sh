#!/bin/sh
# Installs a small root-owned blocklist for local testing (RFC 5737 example space).
set -e
DIR="/Library/Application Support/Hallpass"
FILE="$DIR/blocklist.txt"
sudo mkdir -p "$DIR"
sudo tee "$FILE" <<'EOF'
# Hallpass local test list — safe examples only
example.com
198.51.100.1
EOF
sudo chown root:wheel "$FILE"
sudo chmod 644 "$FILE"
echo "Installed $FILE (root:wheel mode 644)"