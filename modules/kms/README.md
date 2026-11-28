# kms

Crea un key ring por ubicación con las mismas llaves en cada uno, normalmente una por servicio, y da `roles/cloudkms.cryptoKeyEncrypterDecrypter` a los agentes que cifran con cada llave. Lo usa `2-security` en el proyecto `security`, con un key ring en `us-central1` y otro en `us-east4`, porque una llave CMEK tiene que estar en la misma región que el recurso que cifra.

Las llaves rotan cada 90 días por defecto.

## Entradas

| Variable | Descripción |
|---|---|
| `proyecto` | Proyecto donde viven los key rings |
| `nombre` | Nombre del key ring, igual en todas las ubicaciones |
| `ubicaciones` | Regiones donde se crea un key ring |
| `llaves` | Nombres de las llaves de cada key ring |
| `rotacion` | Periodo de rotación, por defecto `7776000s` (90 días) |
| `nivel_proteccion` | `SOFTWARE` (por defecto) o `HSM` |
| `encriptadores` | Llave => miembros que pueden cifrar y descifrar con ella, en todas las ubicaciones |
| `etiquetas` | Etiquetas de las llaves |

## Salidas

`anillos` (ubicación => ID del key ring) y `llaves` (ubicación => llave => ID de la llave).
