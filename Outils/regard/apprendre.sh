#!/bin/bash
# Réapprend les mots du regard. Demande la moitié « texte » de SigLIP 2, qui n'est pas dans Mind :
#   https://huggingface.co/FluidInference/siglip2-base-patch16-256-coreml (siglip2-base-patch16-256-text-fp16.mlpackage et tokenizer.json, 599 Mo, licence Apache 2.0)
#   ./Outils/regard/apprendre.sh <dossier où ils se trouvent>
set -euo pipefail
cd "$(dirname "$0")/../.."
[[ -f "${1:-}/tokenizer.json" ]] || { echo "Dis-moi où sont les fichiers de SigLIP 2 : voir l'en-tête de ce script."; exit 1; }
work=$(mktemp -d)
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun swiftc -O -swift-version 5 -target arm64-apple-macos26.0 -o "$work/apprendre" Mind/Brain/Glossary.swift Mind/Model/Text.swift Outils/regard/main.swift
"$work/apprendre" "$1/siglip2-base-patch16-256-text-fp16.mlpackage" "$1/tokenizer.json" Outils/regard/mots.txt Mind/Resources/Regard.mots
