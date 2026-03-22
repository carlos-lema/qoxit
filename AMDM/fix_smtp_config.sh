#!/bin/bash
# Script para ACTUALIZAR configuración SMTP en el servidor
# Ejecutar como: bash fix_smtp_config.sh

echo "╔════════════════════════════════════════════════════════════╗"
echo "║  ACTUALIZAR CONFIGURACIÓN SMTP                            ║"
echo "╚════════════════════════════════════════════════════════════╝"

MSMTP_CONFIG="/home/qoxit/.msmtprc"
MAILRC_CONFIG="/home/qoxit/.mailrc"

echo -e "\n1️⃣ CORRIGIENDO .msmtprc..."

# Hacer respaldo
cp "$MSMTP_CONFIG" "${MSMTP_CONFIG}.backup.$(date +%s)"
echo "   ✅ Respaldo creado: ${MSMTP_CONFIG}.backup.*"

# Crear configuración correcta
cat <<'EOF' > "$MSMTP_CONFIG"
defaults
auth           off
tls            off
tls_starttls   off
tls_certcheck  off
tls_trust_file /etc/pki/tls/certs/ca-bundle.crt
logfile        /home/qoxit/logs/msmtp.log
timeout        30

account respaldos@asistencial.com.uy
host mail.asistencial.com.uy
port 25
from respaldos@asistencial.com.uy
user respaldos@asistencial.com.uy
passwordeval "cat /home/qoxit/.msmtp_pass"

account default : respaldos@asistencial.com.uy
EOF

chmod 600 "$MSMTP_CONFIG"
chown qoxit:qoxit "$MSMTP_CONFIG"
echo "   ✅ .msmtprc actualizado:"
echo "      - auth: OFF (servidor no requiere autenticación)"
echo "      - tls: OFF (puerto 25 sin TLS)"
echo "      - Cuenta: respaldos@asistencial.com.uy"

echo -e "\n2️⃣ CORRIGIENDO .mailrc..."

# Hacer respaldo
cp "$MAILRC_CONFIG" "${MAILRC_CONFIG}.backup.$(date +%s)"
echo "   ✅ Respaldo creado: ${MAILRC_CONFIG}.backup.*"

# Crear configuración correcta (SIN TYPO)
cat <<'EOF' > "$MAILRC_CONFIG"
set sendmail="/usr/bin/msmtp"
set mta="/usr/bin/msmtp"
set from="respaldos@asistencial.com.uy"
EOF

chmod 600 "$MAILRC_CONFIG"
chown qoxit:qoxit "$MAILRC_CONFIG"
echo "   ✅ .mailrc actualizado:"
echo "      - Corregido typo: de 'rerespaldos' a 'respaldos'"
echo "      - Agregada opción mta"
echo "      - from correcto"

echo -e "\n3️⃣ PRUEBAS:"

echo -e "\n   Enviando email de prueba a respaldos@asistencial.com.uy..."

TEST_SUBJECT="Test SMTP - $(date '+%Y-%m-%d %H:%M:%S')"

echo "Test desde $(hostname)" | \
  msmtp -a default respaldos@asistencial.com.uy \
  -s "$TEST_SUBJECT" 2>&1

if [[ $? -eq 0 ]]; then
    echo "   ✅ EMAIL ENVIADO EXITOSAMENTE"
else
    echo "   ❌ Error al enviar. Ver log:"
    tail -5 /home/qoxit/logs/msmtp.log
fi

echo -e "\n4️⃣ VERIFICACIÓN FINAL:"
echo ""
echo "   Archivo .msmtprc:"
wc -l "$MSMTP_CONFIG"
echo ""
echo "   Archivo .mailrc:"
wc -l "$MAILRC_CONFIG"
echo ""
echo "   Log SMTP:"
tail -3 /home/qoxit/logs/msmtp.log

echo -e "\n╔════════════════════════════════════════════════════════════╗"
echo "║  CONFIGURACIÓN ACTUALIZADA                                 ║"
echo "║  Puedes ejecutar el backup ahora:                          ║"
echo "║  /home/qoxit/AMDM/backup_semanal_gcp_v2.sh                ║"
echo "╚════════════════════════════════════════════════════════════╝"
