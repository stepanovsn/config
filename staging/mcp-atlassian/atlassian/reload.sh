#!/bin/bash

systemctl --user daemon-reload
systemctl --user restart --now mcp-atlassian.service
