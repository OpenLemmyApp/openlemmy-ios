#!/bin/sh
# The 0.19 instance uses the database the image makes; the 1.0 one gets its own.
set -e
psql -v ON_ERROR_STOP=1 --username lemmy --dbname lemmy19 -c "CREATE DATABASE lemmy10 OWNER lemmy;"
