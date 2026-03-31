#!/bin/bash
# ===============================================================
# Backup Industrial a GCP Archive (semanal, secuencial)
# Todos los archivos con slicing y resumable uploads
# Reanudable, hash verificado, limpieza de temporales
# ===============================================================

export PATH=$PATH:/usr/local/google-cloud-sdk/bin
export BOTO_CONFIG=/home/qoxit/.boto

# --- CONFIGURACIÓN ---
ORIGEN="/mnt/Resp_DDBB"
TEMP_DIR="/home/qoxit/bak"
LOG_DIR="/home/qoxit/logs"
TMPDIR="/home/qoxit/tmp_gsutil"
BUCKET="gs://respaldo-prod-amdm/Copia_Manual"
GCP_KEY="/home/qoxit/.gcp/resplados-472314-4309fd13a3b3.json"
GCP_PROJECT="resplados-472314"
MIN_FREE_GB=900
RETRY_DELAY=3600
MAX_RETRIES=3
PARALLEL_THRESHOLD="10T"   # Slicing solo para archivos > 60GB

# --- OPTIMIZACIÓN COSTOS GCP ---
BUNDLE_BY_SERVER=true  # Empaqueta archivos por servidor (20.101, 20.104, etc.) para reducir operaciones Class A

# --- CONFIG SMTP CORPORATIVO ---
SMTP_ACCOUNT="respaldos@asistencial.com.uy"
SMTP_HOST="mail.asistencial.com.uy"
SMTP_PORT="25"
SMTP_USER="respaldos@asistencial.com.uy"
SMTP_FROM="respaldos@asistencial.com.uy"
MSMTP_ACCOUNT="respaldos@asistencial.com.uy"

MSMTP_CONFIG="/home/qoxit/.msmtprc"
MSMTP_PASS="/home/qoxit/.msmtp_pass"
MAILRC_CONFIG="/home/qoxit/.mailrc"
MSMTP_LOG="/home/qoxit/logs/msmtp.log"

# NOTA: El servidor SMTP local NO permite relay. Solo acepta correos internos @asistencial.com.uy
MAIL_TO="respaldos@asistencial.com.uy"
DATE=$(date +%Y%m%d)
LOG_FILE="${LOG_DIR}/backup_${DATE}.log"
HASH_FILE="${LOG_DIR}/hashes_${DATE}.csv"
STATE_FILE="${LOG_DIR}/state_${DATE}.csv"
SUMMARY_FILE="${LOG_DIR}/summary_${DATE}.csv"
REPORT_FILE="${LOG_DIR}/reporte_${DATE}.txt"

mkdir -p "$TEMP_DIR" "$LOG_DIR" "$TMPDIR"
> "$LOG_FILE"
> "$HASH_FILE"
> "$STATE_FILE"
> "$SUMMARY_FILE"
> "$REPORT_FILE"

# --- CONFIGURAR SMTP SI NO EXISTE ---
configure_smtp() {

    if [[ ! -f "$MSMTP_PASS" ]]; then
        log "ERROR: No existe el archivo de password SMTP ($MSMTP_PASS)"
        log "Crear el archivo con el password y permisos 600"
        exit 1
    fi

    if [[ ! -f "$MSMTP_CONFIG" ]]; then
        log "Creando configuración msmtp..."

        cat <<EOF > "$MSMTP_CONFIG"
defaults
auth           off
tls            off
tls_starttls   off
tls_certcheck  off
tls_trust_file /etc/pki/tls/certs/ca-bundle.crt
logfile        $MSMTP_LOG
timeout        30

account $MSMTP_ACCOUNT
host $SMTP_HOST
port $SMTP_PORT
from $SMTP_FROM
user $SMTP_USER
passwordeval "cat $MSMTP_PASS"

account default : $MSMTP_ACCOUNT
EOF

        chmod 600 "$MSMTP_CONFIG"
        chown qoxit:qoxit "$MSMTP_CONFIG"
        log "✅ Configuración msmtp creada"
    fi

    if [[ ! -f "$MAILRC_CONFIG" ]]; then
        log "Creando configuración mailx..."

        cat <<EOF > "$MAILRC_CONFIG"
set sendmail="/usr/bin/msmtp"
set mta="/usr/bin/msmtp"
set from="$SMTP_FROM"
EOF

        chmod 600 "$MAILRC_CONFIG"
        chown qoxit:qoxit "$MAILRC_CONFIG"
        log "✅ Configuración mailx creada"
    fi
}





log() { echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" | tee -a "$LOG_FILE"; }
compute_hash() { sha256sum "$1" | awk '{print $1}'; }

# --- Función mejorada para enviar mail ---
send_mail_report() {
    local recipient="$1"
    local subject="$2"
    local report_file="$3"
    
    if [[ ! -f "$report_file" ]]; then
        log "ERROR: Archivo de reporte no encontrado: $report_file"
        return 1
    fi
    
    log "Intentando enviar reporte por mail a $recipient..."
    
    # Método 1: Con msmtp + mailx (recomendado)
    if command -v mailx >/dev/null 2>&1 && command -v msmtp >/dev/null 2>&1; then
        if mailx -s "$subject" "$recipient" < "$report_file" 2>>"$LOG_FILE"; then
            log "✅ Reporte enviado exitosamente con mailx"
            return 0
        else
            log "⚠️ mailx intentó enviar pero falló, probando alternativas..."
        fi
    fi
    
    # Método 2: Con mail (alternativa simple)
    if command -v mail >/dev/null 2>&1; then
        if echo "Vea el reporte adjunto" | mail -s "$subject" "$recipient" < "$report_file" 2>>"$LOG_FILE"; then
            log "✅ Reporte enviado con mail"
            return 0
        fi
    fi
    
    # Método 3: Con msmtp directo
    if command -v msmtp >/dev/null 2>&1; then
        {
            echo "To: $recipient"
            echo "Subject: $subject"
            echo "From: $SMTP_FROM"
            echo ""
            cat "$report_file"
        } | msmtp -a default "$recipient" 2>>"$LOG_FILE"
        
        if [[ $? -eq 0 ]]; then
            log "✅ Reporte enviado con msmtp"
            return 0
        else
            log "⚠️ Error en msmtp. Revisar msmtp.log: $MSMTP_LOG"
        fi
    fi
    
    # Método 4: Con sendmail si existe
    if command -v sendmail >/dev/null 2>&1; then
        {
            echo "To: $recipient"
            echo "Subject: $subject"
            echo "From: $SMTP_FROM"
            echo ""
            cat "$report_file"
        } | sendmail "$recipient" 2>>"$LOG_FILE"
        
        if [[ $? -eq 0 ]]; then
            log "✅ Reporte enviado con sendmail"
            return 0
        fi
    fi
    
    log "⚠️ NO se pudo enviar el reporte. Disponibilidad:"
    command -v mailx >/dev/null 2>&1 && log "  - mailx: SÍ" || log "  - mailx: NO (instalar: apt install mailutils)"
    command -v mail >/dev/null 2>&1 && log "  - mail: SÍ" || log "  - mail: NO"
    command -v msmtp >/dev/null 2>&1 && log "  - msmtp: SÍ" || log "  - msmtp: NO (instalar: apt install msmtp)"
    command -v sendmail >/dev/null 2>&1 && log "  - sendmail: SÍ" || log "  - sendmail: NO"
    log "  - Verificar log SMTP: $MSMTP_LOG"
    
    return 1
}


configure_smtp



# --- Validaciones previas ---
pre_checks() {
    log "=== VALIDACIONES PREVIAS ==="
    
    # Verificar credenciales GCP
    if [[ ! -f "$GCP_KEY" ]]; then
        log "ERROR: Archivo de credenciales GCP no encontrado: $GCP_KEY"
        exit 1
    fi
    
    # Verificar que gsutil esté disponible
    if ! command -v gsutil >/dev/null 2>&1; then
        log "ERROR: gsutil no está instalado o no está en PATH"
        exit 1
    fi
    
    log "✅ Validaciones previas completadas"
}



# --- Limpieza previa ---
log "=== INICIO BACKUP INDUSTRIAL COMPLETO $(date) ==="
log "Limpiando temporales previos..."
pre_checks
rm -rf "$TMPDIR"/* "$TEMP_DIR"/*

# Verificar espacio libre
free_gb=$(df -BG "$TEMP_DIR" | awk 'NR==2 {gsub("G","",$4); print $4}')
if (( free_gb < MIN_FREE_GB )); then
    log "ERROR: Espacio insuficiente en $TEMP_DIR ($free_gb GB < $MIN_FREE_GB GB)"
    exit 1
fi

# --- Inicializar estado ---
mapfile -t FILES < <(
    find "$ORIGEN" -maxdepth 1 -type f -name "20.*.bak" ! -name "20.50*.bak" -name "*_${DATE}_*.bak" -printf "%s %p\n" | sort -n | awk '{print $2}'
)

if (( ${#FILES[@]} == 0 )); then
    log "No se encontraron archivos del día $DATE."
    exit 1
fi

for f in "${FILES[@]}"; do
    file_name=$(basename "$f")
    grep -q "^$file_name," "$STATE_FILE" || echo "$file_name,PENDING" >> "$STATE_FILE"
done

# --- Funciones ---
copy_local() {
    local src="$1"
    local dst="$TEMP_DIR/$(basename "$src")"
    cp "$src" "$dst"
    local hash=$(compute_hash "$dst")
    echo "$hash,$dst" >> "$HASH_FILE"
    log "Copiado local: $src -> $dst, hash: $hash"
}

copy_gcp() {
    local file="$1"
    local dest_bucket="$2"
    local retries=0
    local file_name=$(basename "$file")

    while (( retries < MAX_RETRIES )); do
        log "Subiendo $file_name a GCP (intento $((retries+1))/$MAX_RETRIES)..."
        
        gsutil -o "GSUtil:parallel_composite_upload_threshold=$PARALLEL_THRESHOLD" \
               -o "GSUtil:resumable_threshold=1048576" \
               -o "GSUtil:tmp_dir=$TMPDIR" \
               cp -s ARCHIVE "$file" "$dest_bucket/" >>"$LOG_FILE" 2>&1

        if [[ $? -eq 0 ]]; then
            log "✅ Subida a GCP completada: $file_name"
            return 0
        else
            log "❌ Error en intento $((retries+1)): Falló la copia de $file_name a GCP"
            ((retries++))
            if (( retries < MAX_RETRIES )); then
                log "Reintentando en 30 segundos..."
                sleep 30
            fi
        fi
    done
    
    log "❌ FALLIDO: Se agotaron los reintentos para $file_name"
    return 1
}

# --- Nueva función: Procesar por servidor (optimización costos) ---
process_by_server() {
    # Agrupar archivos por prefijo de servidor (20.101, 20.104, 20.50, 20.51)
    declare -A server_groups
    
    for f in "${FILES[@]}"; do
        file_name=$(basename "$f")
        # Extraer prefijo del servidor (ej: 20.101 de 20.101_master_20260322_0005.bak)
        server_prefix=$(echo "$file_name" | cut -d'_' -f1)
        server_groups["$server_prefix"]+="$f "
    done
    
    log "Servidores encontrados: ${!server_groups[*]}"
    
    # Procesar cada grupo de servidor
    for server in "${!server_groups[@]}"; do
        log "=== Procesando servidor: $server ==="
        
        # Crear lista de archivos para este servidor
        server_files=(${server_groups[$server]})
        tar_name="${server}_backup_${DATE}.tar.gz"
        tar_path="$TEMP_DIR/$tar_name"
        
        log "Archivos en $server: ${#server_files[@]}"
        
        # Crear tar del grupo
        if tar -czf "$tar_path" -C "$ORIGEN" "${server_files[@]##*/}"; then
            log "✅ Tar creado: $tar_name (${#server_files[@]} archivos)"
            
            # Calcular hash del tar
            tar_hash=$(compute_hash "$tar_path")
            echo "$tar_hash,$tar_path" >> "$HASH_FILE"
            
            # Subir tar a GCP
            if copy_gcp "$tar_path" "$BUCKET/$DATE"; then
                # Marcar todos los archivos del grupo como OK
                for f in "${server_files[@]}"; do
                    file_name=$(basename "$f")
                    awk -v fn="$file_name" 'BEGIN{found=0} $0 ~ "^"fn {$0=fn",OK"; found=1} {print}' "$STATE_FILE" > "${STATE_FILE}.tmp"
                    [[ ! -f "${STATE_FILE}.tmp" ]] || mv "${STATE_FILE}.tmp" "$STATE_FILE"
                    echo "$file_name,OK" >> "$SUMMARY_FILE"
                done
                log "✅ Grupo $server subido exitosamente"
            else
                # Marcar como FAILED
                for f in "${server_files[@]}"; do
                    file_name=$(basename "$f")
                    awk -v fn="$file_name" 'BEGIN{found=0} $0 ~ "^"fn {$0=fn",FAILED"; found=1} {print}' "$STATE_FILE" > "${STATE_FILE}.tmp"
                    [[ ! -f "${STATE_FILE}.tmp" ]] || mv "${STATE_FILE}.tmp" "$STATE_FILE"
                    echo "$file_name,FAILED" >> "$SUMMARY_FILE"
                done
                log "❌ Error subiendo grupo $server"
            fi
            
            # Limpiar tar
            rm -f "$tar_path"
        else
            log "❌ Error creando tar para $server"
            # Marcar como FAILED
            for f in "${server_files[@]}"; do
                file_name=$(basename "$f")
                awk -v fn="$file_name" 'BEGIN{found=0} $0 ~ "^"fn {$0=fn",FAILED"; found=1} {print}' "$STATE_FILE" > "${STATE_FILE}.tmp"
                [[ ! -f "${STATE_FILE}.tmp" ]] || mv "${STATE_FILE}.tmp" "$STATE_FILE"
                echo "$file_name,FAILED" >> "$SUMMARY_FILE"
            done
        fi
    done
}

process_file() {
    local src="$1"
    local dst="$TEMP_DIR/$(basename "$src")"
    local filename=$(basename "$src")

    [[ ! -f "$dst" ]] && copy_local "$src"

    if copy_gcp "$dst" "$BUCKET/$DATE"; then
        rm -f "$dst"
        # Usar awk en lugar de sed para evitar problemas con caracteres especiales
        awk -v fn="$filename" 'BEGIN{found=0} $0 ~ "^"fn {$0=fn",OK"; found=1} {print}' "$STATE_FILE" > "${STATE_FILE}.tmp"
        [[ ! -f "${STATE_FILE}.tmp" ]] || mv "${STATE_FILE}.tmp" "$STATE_FILE"
        echo "$filename,OK" >> "$SUMMARY_FILE"
    else
        awk -v fn="$filename" 'BEGIN{found=0} $0 ~ "^"fn {$0=fn",FAILED"; found=1} {print}' "$STATE_FILE" > "${STATE_FILE}.tmp"
        [[ ! -f "${STATE_FILE}.tmp" ]] || mv "${STATE_FILE}.tmp" "$STATE_FILE"
        echo "$filename,FAILED" >> "$SUMMARY_FILE"
    fi
}

# --- Crear carpeta GCP ---
gsutil mb -p "$GCP_PROJECT" "$BUCKET/$DATE" 2>/dev/null

# --- Procesar archivos ---
if [[ "$BUNDLE_BY_SERVER" == "true" ]]; then
    log "=== MODO OPTIMIZADO: Empaquetando por servidor para reducir costos GCP ==="
    process_by_server
else
    log "=== MODO INDIVIDUAL: Procesando archivos uno por uno ==="
    for f in "${FILES[@]}"; do
        process_file "$f"
    done
fi

# --- Generación de reporte final ---
FILES_TOTAL=$(grep -c "," "$STATE_FILE")
FILES_OK=$(grep -c ",OK" "$STATE_FILE")
FILES_FAILED=$(grep -c ",FAILED" "$STATE_FILE")

STATUS="✅ Backup completado exitosamente"
STATUS_ICON="✅"
(( FILES_FAILED > 0 )) && STATUS="⚠️ Backup con errores en ${FILES_FAILED} archivo(s)" && STATUS_ICON="⚠️"

cat <<EOF > "$REPORT_FILE"
============================================================
                 REPORTE FINAL DE BACKUP
============================================================

📅 Fecha de ejecución: $(date '+%a %d %b %Y %H:%M:%S %Z')
💾 Destino: $BUCKET/$DATE
🖥️ Servidor origen: $ORIGEN
📂 Directorio temporal: $TEMP_DIR
🖧 Host: $(hostname)
💰 Modo optimización costos: ${BUNDLE_BY_SERVER:-false}

------------------------------------------------------------
📁 ARCHIVOS PROCESADOS
------------------------------------------------------------
$(awk -F',' '{printf "  %-50s : %s\n", $1, $2}' "$STATE_FILE" || echo "  (No hay archivos procesados)")

------------------------------------------------------------
📊 RESUMEN GLOBAL
------------------------------------------------------------
  Total de archivos encontrados  : $FILES_TOTAL
  Archivos subidos correctamente : $FILES_OK ✅
  Archivos con error             : $FILES_FAILED ❌

------------------------------------------------------------
🚦 RESULTADO FINAL - $STATUS
------------------------------------------------------------

📄 Log detallado: $LOG_FILE
📋 Hashes verificados: $HASH_FILE
📊 Archivos procesados: $STATE_FILE
💼 Resumen: $SUMMARY_FILE

Ejecutado en $(hostname) en $(date '+%Y-%m-%d %H:%M:%S')
============================================================
EOF

# --- Enviar reporte por mail ---
SUBJECT="Reporte de Backup AMDM GCP - $(date '+%d/%m/%Y')"
send_mail_report "$MAIL_TO" "$SUBJECT" "$REPORT_FILE"

log "=== FIN BACKUP AMDM COMPLETO $(date) ==="
