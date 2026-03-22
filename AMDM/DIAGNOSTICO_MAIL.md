# 🔧 GUÍA DE DIAGNÓSTICO Y SOLUCIÓN - Envío de Mail del Backup

## Problema
El script de backup no envía el reporte por mail al finalizar.

---

## 1️⃣ DIAGNÓSTICO RÁPIDO

### Verificar qué herramientas están instaladas:
```bash
# En el servidor Linux ejecutar:
which mailx mail msmtp sendmail
```

Posible salida:
```
/usr/bin/mailx     ← Si existe: BIEN
/usr/bin/mail      ← Alternativa
/usr/bin/msmtp     ← Enviador SMTP
/usr/sbin/sendmail ← Última opción
```

### Ver si hay errores en el log SMTP:
```bash
tail -f /home/qoxit/logs/msmtp.log
```

---

## 2️⃣ SOLUCIONES POR ORDEN DE PROBABILIDAD

### ✅ SOLUCIÓN 1: Instalar mailx/mailutils (MÁS PROBABLE)

```bash
# Si no tienes mailx instalado:
sudo apt update
sudo apt install mailutils  # Instala mailx + postfix

# Verifica:
which mailx
mailx -V
```

El nuevo script detectará automáticamente `mailx` y lo usará.

---

### ✅ SOLUCIÓN 2: Verificar/Configurar msmtp

#### 2.a) Crear archivo de password:
```bash
# En el servidor, como usuario qoxit:
mkdir -p /home/qoxit/.gcp

# Guardar el password SMTP en archivo:
echo "TU_PASSWORD_AQUI" > /home/qoxit/.msmtp_pass
chmod 600 /home/qoxit/.msmtp_pass
chown qoxit:qoxit /home/qoxit/.msmtp_pass
```

#### 2.b) Instalar msmtp si no existe:
```bash
sudo apt install msmtp msmtp-mta
```

#### 2.c) El script AUTO-configura msmtp en:
- `/home/qoxit/.msmtprc` (config SMTP)
- `/home/qoxit/.mailrc` (config mailx)
- `/home/qoxit/logs/msmtp.log` (log de debug)

#### 2.d) Probar msmtp manualmente:
```bash
echo "Cuerpo del email" | \
  msmtp -a respaldos@asistencial.com.uy respaldos@asistencial.com.uy

# Revisar log para errores:
cat /home/qoxit/logs/msmtp.log
```

---

### ✅ SOLUCIÓN 3: Ajustar configuración SMTP para puerto 25

El nuevo script usa:
```
SMTP_HOST="mail.asistencial.com.uy"
SMTP_PORT="25"
tls=off          # ← CAMBIADO: Desactivado TLS para puerto 25
tls_starttls=on  # ← Pero STARTTLS activo
```

Si el servidor requiere **TLS obligatorio** en puerto 465, cambiar en el script:
```bash
# En la configuración de msmtp (línea ~52):
SMTP_PORT="465"
tls=on
tls_starttls=off
```

---

### ✅ SOLUCIÓN 4: Postfix + mailx (Alternativa completa)

Si ninguna de las anteriores funciona:

```bash
# Instalar Postfix (agente de mail local)
sudo apt install postfix

# En la instalación, seleccionar: "Internet Site"
# Configurar como retransmisión SMTP

# El comando 'mail' enviará automáticamente a través de postfix
echo "Test" | mail -s "Test" respaldos@asistencial.com.uy

# Ver estado de Postfix:
sudo systemctl status postfix
sudo maillog  # O: tail -f /var/log/mail.log
```

---

## 3️⃣ VERIFICACIÓN COMPLETA

### Script de test rápido:
```bash
#!/bin/bash
echo "=== DIAGNÓSTICO MAIL ==="

echo -e "\n1. Herramientas disponibles:"
which mailx mail msmtp sendmail || echo "NINGUNA ENCONTRADA!"

echo -e "\n2. Archivo de password SMTP:"
[[ -f /home/qoxit/.msmtp_pass ]] && echo "✅ Existe" || echo "❌ Falta"

echo -e "\n3. Configuración msmtp:"
[[ -f /home/qoxit/.msmtprc ]] && echo "✅ Existe" || echo "❌ Falta"

echo -e "\n4. Permisos:"
ls -la /home/qoxit/.msmtp_pass /home/qoxit/.msmtprc 2>/dev/null

echo -e "\n5. Prueba de envío:"
echo "Test desde $(hostname)" | \
  mailx -s "Test $(date)" respaldos@asistencial.com.uy && \
  echo "✅ Enviado!" || \
  echo "❌ Error"

echo -e "\n6. Log SMTP (últimas líneas):"
tail -5 /home/qoxit/logs/msmtp.log 2>/dev/null || echo "Sin log"
```

Guardar como `test_mail.sh` y ejecutar:
```bash
chmod +x test_mail.sh
./test_mail.sh
```

---

## 4️⃣ VARIABLES EN EL SCRIPT

Si necesitas cambiar los datos de SMTP, editar en [backup_semanal_gcp_v2.sh](backup_semanal_gcp_v2.sh):

```bash
# Líneas ~14-19:
SMTP_ACCOUNT="respaldos@asistencial.com.uy"
SMTP_HOST="mail.asistencial.com.uy"
SMTP_PORT="25"
SMTP_USER="respaldos@asistencial.com.uy"
SMTP_FROM="respaldos@asistencial.com.uy"
MAIL_TO="respaldos@asistencial.com.uy"
```

---

## 5️⃣ TROUBLESHOOTING

### El script intentará 4 métodos:
1. **mailx + msmtp** (recomendado)
2. **mail** (simple)
3. **msmtp directo** (sin mailx)
4. **sendmail** (último recurso)

Si todos fallan, verá en el log cuál esaproblemático y mostrará qué instalar.

### Ver logs de intentos:
```bash
# Log actual del backup:
tail -f /home/qoxit/logs/backup_YYYYMMDD.log

# Log SMTP específico:
cat /home/qoxit/logs/msmtp.log

# Ver si se creó el reporte:
cat /home/qoxit/logs/reporte_YYYYMMDD.txt
```

---

## ✨ RESUMEN DE CAMBIOS EN EL SCRIPT

- ✅ Función `send_mail_report()` independiente y robusta
- ✅ Soporte para 4 métodos de envío (fallback automático)
- ✅ Inicio dinámico de configuración SMTP
- ✅ Mejor logging de intentos de envío
- ✅ Diagnóstico automático de herramientas disponibles
- ✅ Validaciones previas con `pre_checks()`
- ✅ Mejor manejo de caracteres especiales en rutas
- ✅ Reintentos mejorados con logging
- ✅ Reporte más detallado

---

## 📞 SOPORTE

Si luego de seguir estos pasos el mail sigue sin funcionar:

1. Ejecutar script de test
2. Compartir output de `/home/qoxit/logs/backup_YYYYMMDD.log`
3. Compartir output de `/home/qoxit/logs/msmtp.log`
4. Verificar si el servidor de mail `mail.asistencial.com.uy` requiere autenticación diferente
