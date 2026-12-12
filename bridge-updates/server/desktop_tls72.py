"""Create one local-only TLS identity in the current user's private profile."""
from pathlib import Path
from datetime import datetime, timedelta, timezone
import ipaddress, os, sys
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

folder=Path(sys.argv[1]);folder.mkdir(parents=True,exist_ok=True,mode=0o700)
key=ec.generate_private_key(ec.SECP256R1());name=x509.Name([x509.NameAttribute(NameOID.COMMON_NAME,'JARVIS Desktop LAN')])
now=datetime.now(timezone.utc)
cert=(x509.CertificateBuilder().subject_name(name).issuer_name(name).public_key(key.public_key())
      .serial_number(x509.random_serial_number()).not_valid_before(now-timedelta(minutes=5))
      .not_valid_after(now+timedelta(days=365))
      .add_extension(x509.SubjectAlternativeName([x509.DNSName('localhost'),x509.IPAddress(ipaddress.ip_address('127.0.0.1'))]),critical=False)
      .sign(key,hashes.SHA256()))
for file,data in [('key.pem',key.private_bytes(serialization.Encoding.PEM,serialization.PrivateFormat.PKCS8,serialization.NoEncryption())),('cert.pem',cert.public_bytes(serialization.Encoding.PEM))]:
    target=folder/file;pending=folder/(file+'.pending')
    with pending.open('wb') as handle:handle.write(data)
    os.chmod(pending,0o600);os.replace(pending,target)
