#!/bin/sh
name=$(printf '%s' "${1:-main}" | tr -cd 'A-Za-z0-9_-')
exec tmux new -A -s "${name:-main}"
