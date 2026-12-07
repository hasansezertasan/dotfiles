# Repository instructions

Persist research notes in `docs/research/` and decisions as MADR records in
`docs/adr/`. Give both sequential four-digit filename prefixes, link each ADR to
its related research when present, and commit them with the related work.

## Merged settings

`link.sh` merges each file listed in `MERGED_FILES` from `merge/` into the real
file under `$HOME`. It adds and overwrites keys and never deletes them (ADR
0029). When you remove a key from a file in `merge/`, also delete it from the
real file in the same change, for example:

```sh
f=~/.claude/settings.json
cp -p "$f" "$f.tmp" && jq 'del(.someKey)' "$f" > "$f.tmp" && mv "$f.tmp" "$f"
```

`cp -p` first keeps the file's mode. Run it when no Claude Code session is
saving settings, or check the key is gone afterwards.

Say in the commit or PR description that other machines need the same manual
step. When you rename a key, treat it as removing the old key and adding the new
one.
