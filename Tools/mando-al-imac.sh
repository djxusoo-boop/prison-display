#!/bin/zsh
# Pone en el iMac la página del mando tal como está en Sources/Remote.swift,
# sin reinstalar la app: solo sirve si la app instalada en el iMac es la
# misma versión que VERSION y si el cambio es solo de la página.
set -e
cd "${0:A:h}/.."
version=$(<VERSION)
salida="build/mando-$version.html"
python3 - "$salida" <<'PY'
import sys
s=open('Sources/Remote.swift').read()
i=s.index('static let html = """')+len('static let html = """\n'); j=s.index('    """',i)
open(sys.argv[1],'w').write('\n'.join(l[4:] if l.startswith('    ') else l for l in s[i:j].split('\n')))
PY
K=(-i ssh-access/id_ed25519 -o BatchMode=yes -o UserKnownHostsFile=ssh-access/known_hosts)
instalada=$(ssh $K xuso@imac-de-xuso.local 'defaults read "/Applications/PRISON DISPLAY iMac.app/Contents/Info.plist" CFBundleShortVersionString')
[[ "$instalada" == "$version" ]] || { print "El iMac tiene la $instalada y esto es la $version: hay que instalar la app."; exit 1 }
ssh $K xuso@imac-de-xuso.local 'mkdir -p ~/Library/"Application Support/PRISON DISPLAY"'
scp $K "$salida" "xuso@imac-de-xuso.local:Library/Application Support/PRISON DISPLAY/mando-$version.html"
print "Mando $version puesto en el iMac: basta con recargar la página en el móvil."
