#!/bin/sh
# Installs a pre-push hook that runs the repository hygiene check.
cat > "$(git rev-parse --git-dir)/hooks/pre-push" <<'EOF'
#!/bin/sh
python scripts/check_repo.py || python3 scripts/check_repo.py
EOF
chmod +x "$(git rev-parse --git-dir)/hooks/pre-push"
echo "pre-push hook installed"
