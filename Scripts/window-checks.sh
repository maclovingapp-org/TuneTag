#!/bin/bash
# Checks typing, focus and layout in the real window, offscreen and without taking focus.
exec "$(dirname "$0")/screens.sh" --check
