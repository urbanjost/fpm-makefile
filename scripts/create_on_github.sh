#!/bin/bash

gh repo delete fpm-makefile 
gh repo create fpm-makefile --public --source=. --push

# push an existing repository from the command line

git remote add origin https://github.com/urbanjost/fpm-makefile.git
git branch -M main
git push -u origin main
