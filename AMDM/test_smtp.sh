#!/bin/bash
# Script de diagnóstico SMTP detallado para qoxit@nas-gcp

echo "╔════════════════════════════════════════════════════════════╗"
echo "║  DIAGNÓSTICO SMTP DETALLADO                               ║"
echo "╚════════════════════════════════════════════════════════════╝"

# 1. Verificar que el usuario es correcto
echo -e "\n1️⃣ USUARIO ACTUAL:"
whoami
id

# 2. Verificar archivos de configuración
echo -e "\n2️⃣ ARCHIVOS DE CONFIGURACIÓN:"
echo -e "\n  .msmtp_pass:"
[[ -f ~/.msmtp_pass ]] && echo "    ✅ Existe" || echo "    ❌ No existe"
ls -la ~/.msmtp_pass 2>/dev/null | awk '{print "    " $0}'

echo -e "\n  .msmtprc:"
[[ -f ~/.msmtprc ]] && echo "    ✅ Existe" || echo "    ⚠️ No existe (se creará automáticamente)"
if [[ -f ~/.msmtprc ]]; then
    cat ~/.msmtprc | sed 's/^/    /'
fi

echo -e "\n  .mailrc:"
[[ -f ~/.mailrc ]] && echo "    ✅ Existe" || echo "    ⚠️ No existe (se creará automáticamente)"
if [[ -f ~/.mailrc ]]; then
    cat ~/.mailrc | sed 's/^/    /'
fi

# 3. Verificar contenido del password
echo -e "\n3️⃣ CONTENIDO PASSWORD (primero y último carácter):"
if [[ -f ~/.msmtp_pass ]]; then
    pw=$(cat ~/.msmtp_pass)
    echo "    Longitud: ${#pw} caracteres"
    echo "    Primer carácter: ${pw:0:1}"
    echo "    Tiene números: $(echo "$pw" | grep -c '[0-9]') coincidencias"
    echo "    ⚠️ (No mostrando password completo por seguridad)"
else
    echo "    ❌ No existe"
fi

# 4. Conectividad al servidor SMTP
echo -e "\n4️⃣ CONECTIVIDAD AL SERVIDOR SMTP:"
SMTP_HOST="mail.asistencial.com.uy"
SMTP_PORT="25"

echo "    Host: $SMTP_HOST"
echo "    Puerto: $SMTP_PORT"
echo -e "\n    Intentando conexión..."

if timeout 5 bash -c "cat < /dev/null > /dev/tcp/$SMTP_HOST/$SMTP_PORT" 2>/dev/null; then
    echo "    ✅ PUERTO ABIERTO - Servidor responde en puerto 25"
else
    echo "    ❌ PUERTO CERRADO O SERVIDOR NO RESPONDE"
    echo "    Intentando con DNS..."
    nslookup $SMTP_HOST 2>/dev/null | grep -A1 "Name:" || echo "    ❌ No se resuelve DNS"
fi

# 5. Prueba msmtp con verbose
echo -e "\n5️⃣ PRUEBA MSMTP CON DEBUG:"
echo "    Versión de msmtp: $(msmtp --version | head -1)"
echo -e "\n    Intentando enviar email de prueba..."

TEST_EMAIL="test_$(date +%s)@test.local"
TEST_SUBJECT="Test SMTP desde NAS - $(date '+%Y-%m-%d %H:%M:%S')"

# Crear archivo temporal para el email
TMP_EMAIL=$(mktemp)
cat > "$TMP_EMAIL" <<EOF
Subject: $TEST_SUBJECT
From: respaldos@asistencial.com.uy
To: respaldos@asistencial.com.uy
Date: $(date -R)

Este es un email de prueba del script de backup.
Hostname: $(hostname)
Usuario: $(whoami)
Hora: $(date '+%Y-%m-%d %H:%M:%S')
EOF

echo "    Archivo de prueba creado: $TMP_EMAIL"
echo -e "\n    Enviando..."

# Intentar con msmtp directamente (verbose mode)
msmtp -v -a respaldos@asistencial.com.uy respaldos@asistencial.com.uy < "$TMP_EMAIL" 2>&1 | while IFS= read -r line; do
    echo "    | $line"
done

if [[ $? -eq 0 ]]; then
    echo -e "\n    ✅ EMAIL ENVIADO EXITOSAMENTE"
else
    echo -e "\n    ❌ ERROR AL ENVIAR - Ver log detallado arriba"
fi

rm -f "$TMP_EMAIL"

# 6. Log de msmtp anterior
echo -e "\n6️⃣ LOG DE MSMTP (últimas 20 líneas):"
if [[ -f ~/logs/msmtp.log ]]; then
    tail -20 ~/logs/msmtp.log | sed 's/^/    /'
else
    echo "    ⚠️ Log no encontrado en ~/logs/msmtp.log"
fi

# 7. Probar con mailx
echo -e "\n7️⃣ PRUEBA CON MAILX:"
echo "Test mailx - $(date)" | mailx -s "Test Mailx" respaldos@asistencial.com.uy -v 2>&1 | head -5 | sed 's/^/    /'

# 8. Verificar variables de entorno
echo -e "\n8️⃣ VARIABLES DE ENTORNO RELEVANTES:"
echo "    MAIL=$MAIL"
echo "    MAILRC=$MAILRC"
echo "    MSMTPCONFIG=${MSMTPCONFIG:-(no definida)}"
echo "    HOME=$HOME"

# 9. Resumen de disponibilidad
echo -e "\n9️⃣ RESUMEN DISPONIBILIDAD:"
[[ -x /usr/bin/mailx ]] && echo "    ✅ mailx: SÍ" || echo "    ❌ mailx: NO"
[[ -x /usr/bin/mail ]] && echo "    ✅ mail: SÍ" || echo "    ❌ mail: NO"
[[ -x /usr/bin/msmtp ]] && echo "    ✅ msmtp: SÍ" || echo "    ❌ msmtp: NO"
[[ -x /usr/sbin/sendmail ]] && echo "    ✅ sendmail: SÍ" || echo "    ❌ sendmail: NO"

echo -e "\n╔════════════════════════════════════════════════════════════╗"
echo "║  FIN DIAGNÓSTICO                                           ║"
echo "╚════════════════════════════════════════════════════════════╝"
