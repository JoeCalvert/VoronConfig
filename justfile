# VoronConfig — 1-command local check & safe Pi deploy

default:
    @just --list

# Push to origin and run interactive safe deploy on the Pi (validates, diffs, asks y/N)
deploy host="voron.home.arpa" user="pi":
    git push
    ssh -t {{user}}@{{host}} "python3 ~/VoronConfig/tools/deploy.py"

# Push to origin and preview what would change on the Pi without touching live config
dry-run host="voron.home.arpa" user="pi":
    git push
    ssh {{user}}@{{host}} "python3 ~/VoronConfig/tools/deploy.py --dry-run"
