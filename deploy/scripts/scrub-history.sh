#!/bin/bash
# tree-filter for git filter-branch: scrub revoked-key prefixes from PROGRESS.md
if [ -f PROGRESS.md ]; then
  sed -i 's/7cdae111/（已作废）/g' PROGRESS.md
fi
