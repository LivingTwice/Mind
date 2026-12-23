#!/bin/bash
# Récupère les poids de SigLIP 2, l'œil de Mind : 184 Mo, trop lourds pour le dépôt. build.sh l'appelle quand ils manquent.
# Fichier publié par FluidInference d'après Google, licence Apache 2.0. La version est fixée et l'empreinte vérifiée : rien d'autre n'est accepté.
set -euo pipefail
cd "$(dirname "$0")/../.."
to=Mind/Resources/Regard.mlpackage/Data/com.apple.CoreML/weights/weight.bin
sum=da086438b60ada3566f8c91bd8a632462f28d344186e7f60cb5abd223d2e99a8
from=https://huggingface.co/FluidInference/siglip2-base-patch16-256-coreml/resolve/524a5a7d666f23002853831915cf1cc13734f73f/siglip2-base-patch16-256-image-fp16.mlpackage/Data/com.apple.CoreML/weights/weight.bin
good() { [[ -f "$1" && "$(shasum -a 256 "$1" | cut -d' ' -f1)" == "$sum" ]]; }
if good "$to"; then echo "Le regard est déjà là"; exit 0; fi
mkdir -p "$(dirname "$to")"; echo "Téléchargement du regard (184 Mo)…"
curl -fL --retry 3 --progress-bar -o "$to.part" "$from"
if ! good "$to.part"; then rm -f "$to.part"; echo "Le fichier reçu n'a pas la bonne empreinte : il a été écarté"; exit 1; fi
mv "$to.part" "$to"; echo "Le regard est prêt"
