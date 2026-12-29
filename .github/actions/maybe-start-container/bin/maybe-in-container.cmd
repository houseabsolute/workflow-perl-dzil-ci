@echo off
rem There are no containers on Windows, so this only runs the command. It exists so that steps
rem which run on every platform can call maybe-in-container on Windows too.
%*
