# Plantilla · conectividad, acceso y exposición en AWS

El servicio del Encuentro 6, ahora detrás de un **balanceador**, con un **secreto** fuera del repositorio y con dos exposiciones que sobran para encontrarlas, reducirlas y **probar** que quedaron cerradas:

```
                 ┌───────────── red por defecto de AWS (us-east-2) ─────────────┐
 tu IP ──80──►  balanceador (ALB) ──80──► servidor EC2 ──► contenedor :8000 ──► volumen /data
                 │      ▲                   │   (sin SSH)                       (reservas: sin red)
                 │      └ salud: /salud     └──443──► ECR · SSM · Parameter Store
                 └───────────────────────────────────────────────────────────────┘
 GitHub Actions ──SSM (sin puerto abierto)──► servidor          tu terminal ──SSM──► sesión en el servidor
```

La app es **reservas-canchas** (la misma del curso). Trae dos versiones nuevas:

| Etiqueta | Qué es | Qué cambia en el acceso |
|---|---|---|
| `v1.5.1` | La versión corregida del Encuentro 6 | **Cualquiera que llegue por la red puede borrar reservas** |
| `v1.6.0` | Borrar exige `Authorization: Bearer <token>` | El token vive en Parameter Store; sin él → **401** |

## Qué hay en cada carpeta

```
demo-e7-aws/
├── app/  tests/  Dockerfile    ← TU aplicación
├── base/                       ← UNA vez por proyecto: bucket del estado, repositorio ECR, rol de GitHub
│   └── terraform.tfvars        ← EL archivo de configuración del proyecto
├── infra/                      ← el servicio. Su estado vive en S3
├── modules/servicio/           ← un archivo por pregunta:
│   ├── red.tf                  ←   ¿quién puede hablar con quién?   (grupos de seguridad = la tabla de flujos)
│   ├── balanceador.tf          ←   ¿por dónde entra el usuario?     (ALB, salud, destino)
│   ├── identidad.tf            ←   ¿qué puede pedirle la máquina a AWS? (IAM: imágenes, secretos, SSM)
│   └── servidor.tf             ←   la máquina
├── despliegue/                 ← lo que corre DENTRO del servidor en cada despliegue
│   ├── contenedor.conf         ← puerto, volumen, salud y SECRETOS de tu contenedor
│   ├── contenedor.env          ← variables que NO son secretas
│   ├── comprobacion.sh         ← tu prueba real (aquí: crea, lista y borra con el token)
│   └── desplegar.sh            ← preparar (imagen + secretos), arrancar, comprobar, revertir
├── .github/workflows/          ← publicar.yml y desplegar.yml (los mismos del Encuentro 6)
└── scripts/revisar-cuenta.sh   ← revisa todo antes de empezar. Solo lee
```

---

## 0. Antes de empezar

Necesitas Terraform 1.11 o más, la CLI de AWS, `gh` con sesión iniciada, el **plugin de Session Manager** (para entrar al servidor sin SSH, paso 10: [instalación](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-install-plugin.html)) y una cuenta de AWS con permisos para EC2, IAM, S3, ECR, balanceadores y Parameter Store.

**En cada terminal nueva**:

```bash
export AWS_PROFILE=<tu-perfil>
aws sts get-caller-identity
```

## 1. Revisar la cuenta (no crea nada)

```bash
bash scripts/revisar-cuenta.sh
```

Además de lo del Encuentro 6, revisa que la red por defecto tenga subredes en **al menos dos zonas** (el balanceador las pide), que exista el secreto, el plugin de sesiones y si quedó algún balanceador encendido.

## 2. Crear la base (una vez)

Igual que en el Encuentro 6. Edita `base/terraform.tfvars` (proyecto, región, repositorio, `sujeto_github`, entorno, `crear_proveedor_oidc`) y:

```bash
terraform -chdir=base init
terraform -chdir=base plan        # Plan: 11 to add
terraform -chdir=base apply
```

Esta plantilla usa `proyecto = "reservas-canchas-e7"`: su propio bucket, su repositorio ECR y su rol, separados de los del Encuentro 6.

## 3. Conectar `infra/` con la base

```bash
terraform -chdir=base output -raw backend_hcl > infra/backend.hcl
terraform -chdir=base output -raw base_tfvars > infra/base.auto.tfvars
terraform -chdir=infra init -backend-config=backend.hcl
```

El estado de `infra/` vive en S3, con la política que se explicó en el Encuentro 6 (`base/main.tf`).

## 4. Conectar GitHub (una vez)

```bash
REPO=<tu-usuario>/<tu-repo>
gh api -X PUT repos/$REPO/environments/demostracion
gh variable set AWS_ROLE_ARN    --repo $REPO --body "$(terraform -chdir=base output -raw rol_github)"
gh variable set ECR_REPOSITORIO --repo $REPO --body "$(terraform -chdir=base output -raw ecr_repositorio)"
gh variable set AWS_REGION      --repo $REPO --body us-east-2
gh variable set PROYECTO        --repo $REPO --body reservas-canchas-e7
gh variable set ENTORNO         --repo $REPO --body demostracion
```

## 5. Guardar el secreto (una vez)

El token para borrar reservas **no** va en el repositorio, ni en `contenedor.env`, ni en GitHub, ni en Terraform. Va en Parameter Store, cifrado:

```bash
aws ssm put-parameter --region us-east-2 --type SecureString \
  --name /reservas-canchas-e7/demostracion/token-admin \
  --value "$(openssl rand -hex 16)"
```

Para la prueba de "secreto ajeno" del paso 10, crea otro igual con `produccion` en vez de `demostracion`. La máquina **no** debe poder leerlo.

La ruta sigue la forma `/<proyecto>/<entorno>/<nombre>`. La máquina solo puede leer `/<proyecto>/<entorno>/*` (`modules/servicio/identidad.tf`) y el despliegue lo lee en el servidor (`SECRETOS` en `contenedor.conf`). El valor nunca pasa por GitHub.

Por qué no con Terraform: lo que Terraform crea queda escrito en el estado. Un secreto creado con Terraform quedaría en texto plano dentro de `infra/terraform.tfstate`.

## 6. Crear el servicio, con las dos exposiciones que sobran

```bash
terraform -chdir=infra apply -var "acceso_cidr=$(curl -s https://checkip.amazonaws.com)/32" \
  -var acceso_directo=true -var permisos_amplios=true
terraform -chdir=infra output
```

`Plan: 18 to add`. Tarda unos **3 minutos**: el balanceador solo se lleva casi tres. Las dos variables en `true` encienden, a propósito, lo que en el paso 9 vas a encontrar y reducir:

| Variable | Qué abre | Por qué sobra |
|---|---|---|
| `acceso_directo` | El servidor acepta tu IP en el puerto 80 **sin pasar por el balanceador** | El usuario entra por el balanceador; la puerta lateral se salta su salud y sus reglas |
| `permisos_amplios` | Agrega `AmazonSSMManagedInstanceCore` al rol de la máquina | Incluye `ssm:GetParameter` sobre `*`: la máquina puede leer **cualquier** parámetro de la cuenta |

Por defecto las dos valen `false`. Antes del primer despliegue:

```bash
curl http://<url>/salud            # 502 Bad Gateway: el balanceador funciona, detrás nadie responde
```

## 7. Publicar y desplegar

```bash
gh workflow run publicar.yml -f version=v1.5.1
gh workflow run publicar.yml -f version=v1.6.0
gh workflow run desplegar.yml -f version=v1.5.1
```

La salida de `desplegar` tiene un paso nuevo, **Preparar**: baja la imagen **y lee los secretos** antes de tocar lo que corre.

```
── 1. Preparar …/reservas-canchas-e7:v1.5.1
  ✔ imagen
  ✔ secreto TOKEN_ADMIN ← /reservas-canchas-e7/demostracion/token-admin
── 2. Arrancar v1.5.1 y comprobar
  …
RESULTADO desplegada v1.5.1 (verificada con una operación real)
```

## 8. Los flujos necesarios

Antes de cerrar nada, escribe qué comunicaciones **necesita** el servicio. Lo que no esté en la tabla debería estar denegado.

| # | Origen → destino | Puerto | ¿Quién lo necesita? | Regla en `red.tf` |
|---|---|---|---|---|
| 1 | Tu IP → balanceador | TCP 80 | El usuario | `usuario_a_balanceador` |
| 2 | Balanceador → servidor | TCP 80 | El usuario (y la salud del balanceador) | `balanceador_a_servidor` |
| 3 | Servidor → ECR, SSM, Parameter Store | TCP 443 | La operación (desplegar, leer secretos) | `servidor_a_aws` |
| 4 | Tu IP → servidor, directo | TCP 80 | **Nadie** | `acceso_directo` (sobra) |
| 5 | Cualquiera → servidor por SSH | TCP 22 | **Nadie**: se administra por SSM | no existe |
| 6 | Contenedor → reservas | ninguno | La app | volumen `/data`: no tiene red |
| 7 | GitHub Actions → servidor | ninguno | El despliegue | SSM: el servidor pregunta, nadie entra |

**Tres almacenamientos, tres exposiciones distintas.** Las reservas viven en un volumen sin red: solo el contenedor las lee. El token vive en Parameter Store: solo el rol de la máquina lo lee (paso 9). El estado de Terraform vive en S3: solo los administradores de la lista lo leen (Encuentro 6).

Con `v1.5.1`, la red deja pasar y la app no pregunta quién eres:

```bash
curl -X DELETE http://<url>/reservas/2           # {"eliminada": 2} → cualquiera con acceso de red borra
```

## 9. Reducir lo expuesto: diseñado ≠ aplicado

**Riesgo 1 (red).** El servidor acepta peticiones que no pasan por el balanceador. **Medida:** el servidor solo acepta el grupo de seguridad del balanceador.
**Riesgo 2 (identidad).** La máquina puede leer cualquier secreto de la cuenta. **Medida:** solo `/<proyecto>/<entorno>/*`.

Primero el **plan**, con las dos variables en su valor por defecto (`false`):

```bash
terraform -chdir=infra plan -var "acceso_cidr=$(curl -s https://checkip.amazonaws.com)/32"
```

```
  # module.servicio.aws_iam_role_policy_attachment.permisos_amplios[0] will be destroyed
  # module.servicio.aws_vpc_security_group_ingress_rule.acceso_directo[0] will be destroyed
Plan: 0 to add, 0 to change, 2 to destroy.
```

**Prueba ahora, antes del `apply`:**

```bash
curl -m 5 http://<ip-del-servidor>/salud         # {"estado": "ok", …} → 200. ¡Sigue abierto!
```

Un plan es un control **diseñado**. Todavía no protege nada. Ahora sí:

```bash
terraform -chdir=infra apply -var "acceso_cidr=$(curl -s https://checkip.amazonaws.com)/32"
```

Y las dos pruebas, una **permitida** y una **denegada**:

```bash
curl -m 5 http://<url>/salud                     # permitida: 200 por el balanceador
curl -m 5 http://<ip-del-servidor>/salud         # denegada: curl: (28) Connection timed out after 5005 milliseconds
```

Las dos pruebas juntas demuestran el control. Solo la denegada podría ser un servidor caído; solo la permitida no prueba que algo se cerró.

### La red no reemplaza la autorización

```bash
gh workflow run desplegar.yml -f version=v1.6.0
curl -X DELETE http://<url>/reservas/2           # 401 {"error": "borrar requiere el token de administración"}
```

La petición llegó por el camino **permitido**: la red la dejó pasar. La app la rechazó porque no sabe **quién** es. Un grupo de seguridad decide **desde dónde**; la app decide **quién**.

## 10. Desde adentro del servidor, sin SSH

```bash
aws ssm start-session --target "$(terraform -chdir=infra output -raw id_instancia)"
```

Ya dentro (`sh-5.2$`):

```bash
export AWS_PAGER=""
aws ssm get-parameter --region us-east-2 --with-decryption \
  --name /reservas-canchas-e7/demostracion/token-admin --query Parameter.Name --output text
# /reservas-canchas-e7/demostracion/token-admin            ← el suyo: permitido

aws ssm get-parameter --region us-east-2 --with-decryption \
  --name /reservas-canchas-e7/produccion/token-admin --query Parameter.Name --output text
# AccessDeniedException … is not authorized to perform: ssm:GetParameter on resource: …/produccion/token-admin
#   because no identity-based policy allows the ssm:GetParameter action      ← el ajeno: denegado

curl -sS -m 5 http://checkip.amazonaws.com       # curl: (28) Connection timed out  ← solo sale por 443
curl -sS -m 5 https://checkip.amazonaws.com      # tu IP de salida                  ← por 443 sí
getent hosts no-existe.reservas.invalid; echo $? # 2: el nombre no existe (DNS)
sudo ss -tlnp | grep -E ':80 |:22 '              # docker-proxy en 80; sshd en 22, pero ninguna regla lo deja entrar
exit
```

Con `permisos_amplios=true` (antes del paso 9), la lectura de `produccion` **funciona**: así se ve el riesgo.

`--query Parameter.Name` muestra el nombre y no el valor: la prueba es que se pudo leer y descifrar, sin poner el secreto en pantalla.

## 11. Leer el síntoma antes de cambiar una regla

| Lo que ves | Dónde se rompió | Qué NO hacer |
|---|---|---|
| `Could not resolve host` · `getent` sale con 2 | **DNS**: el nombre no existe o está mal escrito | Abrir puertos: el paquete nunca salió |
| `Connection timed out` | **Red**: un grupo de seguridad descartó el paquete en silencio | Culpar a la app: nunca llegó |
| `Connection refused` | Llegaste a la máquina, pero **nada escucha** en ese puerto | Abrir más reglas: la red ya dejó pasar |
| `502 Bad Gateway` del balanceador | El balanceador funciona; **el destino no respondió** | Tocar el DNS o el balanceador |
| `AccessDeniedException` | **IAM**: esa identidad no tiene permiso | Tocar la red: la petición sí llegó a AWS |
| `401` de la app | **La app**: no sabe quién eres | Tocar la red o IAM |

Pruébalo:

```bash
curl -sS -m 5 http://<url-con-una-letra-de-menos>/salud
# curl: (6) Could not resolve host: reservas-canchas-e7-demostracio-….us-east-2.elb.amazonaws.com
```

Y un despliegue que pide un secreto ajeno: cambia `SECRETOS` en `contenedor.conf` a la ruta de `produccion` en una rama y lánzalo desde ella (`gh workflow run desplegar.yml --ref <rama> -f version=v1.6.0`):

```
── 1. Preparar …
  ✔ imagen
  ✘ secreto TOKEN_ADMIN ← /reservas-canchas-e7/produccion/token-admin
  │ An error occurred (AccessDeniedException) when calling the GetParameter operation: …
  NADA cambió: sigue v1.6.0
RESULTADO no se desplegó v1.6.0: sin acceso a /reservas-canchas-e7/produccion/token-admin (falla de acceso, no de versión)
```

## 12. Limpiar

```bash
terraform -chdir=infra destroy -var "acceso_cidr=$(curl -s https://checkip.amazonaws.com)/32"
```

`16 destroyed` en ~1 minuto. **El balanceador cobra por hora**: no lo dejes encendido. La base y los secretos se quedan (centavos al mes). Al final del curso:

```bash
aws ssm delete-parameter --region us-east-2 --name /reservas-canchas-e7/demostracion/token-admin
aws ssm delete-parameter --region us-east-2 --name /reservas-canchas-e7/produccion/token-admin
terraform -chdir=base apply   -var permitir_borrar_estado=true -target=aws_s3_bucket.estado
terraform -chdir=base destroy -var permitir_borrar_estado=true
```

---

## Balanceador de aplicación o de red

Se elige por el **tipo de tráfico**, no por el nombre del producto:

| | De aplicación (ALB) | De red (NLB) |
|---|---|---|
| Entiende | HTTP: rutas, cabeceras, códigos de respuesta | Conexiones TCP/UDP: no sabe qué hay adentro |
| Salud | `GET /salud → 200` | "¿acepta la conexión?" (o HTTP si se lo pides) |
| Sirve para | APIs y webs; repartir por ruta (`/api`, `/admin`) | Bases de datos, juegos, MQTT, protocolos que no son HTTP; IP fija |
| Aquí | Lo usamos: reservas-canchas es HTTP | No: no hay tráfico que no sea HTTP |

## Lo que NO se implementó, y qué problema atendería

| Opción | Qué atiende | Qué NO reemplaza | ¿Hace falta aquí? |
|---|---|---|---|
| **WAF** delante del balanceador | Patrones de ataque conocidos en HTTP (inyección, bots, tasa de peticiones) | La autorización de la app: el 401 lo sigue decidiendo la app | No: el acceso ya está limitado a una IP |
| **Acceso privado** (VPC endpoints, PrivateLink) | Llegar a ECR, SSM y Parameter Store **sin salir a internet** | Los permisos de IAM: el endpoint no decide quién lee | Sería la medida siguiente para el flujo 3 (cuesta por hora, por zona) |
| **Subred privada + NAT** | Que el servidor no tenga IP pública | Los grupos de seguridad | El servidor tiene IP pública solo para salir; ninguna regla deja entrar |
| **HTTPS** | Cifrar el tráfico usuario → balanceador | Nada de lo anterior | Necesita un dominio y un certificado |

## Llevarlo a tu proyecto

1. **Use this template** y pon tu app en `app/`, `tests/`, `Dockerfile`.
2. Escribe **tu tabla de flujos** (paso 8): ¿quién habla con quién, por qué puerto, y quién lo necesita?
3. Elige **dos riesgos** y **una medida** por riesgo. Si la aplicas, haz la prueba permitida y la denegada. Si solo la diseñas, escribe la prueba que harías y di que está pendiente.
4. Secretos: en Parameter Store bajo `/<proyecto>/<entorno>/`, declarados en `SECRETOS` de `contenedor.conf`.

Si tu proyecto corre en local con Docker Compose, el mismo razonamiento sirve: una red interna para la base de datos (sin `ports:`) y un puerto publicado solo para la app. Eso ayuda a pensar, pero **no demuestra** que se haya configurado una red privada en una nube.

Para revisar tu topología con un agente, `network-reviewer` de [estudia-devops-tools](https://github.com/santiagohenao97/estudia-devops-tools) sigue el recorrido del encuentro: flujos, dos riesgos, una medida por riesgo y la prueba permitida/denegada, sin aceptar "abrir todo" como solución.

## Qué se verificó

Probado el 1 de diciembre de 2026 en una cuenta real (`us-east-2`, red por defecto), con Terraform 1.17.2 y el proveedor `aws` 6.x:

- `infra` con las exposiciones: 18 recursos en ~3 minutos (balanceador ~2 min 44 s). `destroy`: 16 recursos en ~1 minuto.
- Antes del primer despliegue: balanceador `502`; servidor directo `Connection refused` en 80 y `Operation timed out` en 22.
- Docker se instala con la salida limitada a 443.
- `v1.5.1` y `v1.6.0` desplegadas y verificadas leyendo el secreto de Parameter Store; con `v1.6.0`, borrar sin token → `401`.
- Plan de reducción `0 to add, 0 to change, 2 to destroy`; entre el plan y el apply la puerta directa siguió respondiendo `200`; después, `Connection timed out`.
- Dentro del servidor: el secreto propio se lee; el de `produccion` da `AccessDeniedException` con la política mínima y se lee con `permisos_amplios=true`.
- Despliegue que pide un secreto ajeno: se detiene en Preparar y no cambia la versión activa.
- La sesión de SSM funciona con la política mínima de `identidad.tf` (sin `AmazonSSMManagedInstanceCore`).

## Qué NO demuestra

- HTTPS, WAF, acceso privado a AWS ni subred privada (tabla de arriba).
- El acceso sigue limitado a **tu IP**: no es un servicio público. Uno público abriría el balanceador (nunca el servidor) a `0.0.0.0/0`, con HTTPS.
- La salida por 443 va a **cualquier** destino, no solo a AWS: limitarla por destino necesita los endpoints privados.
- El token llega al contenedor como variable de entorno: quien pueda correr `docker inspect` en el servidor lo ve. Tampoco se rota.
- Un solo token para todos: no hay usuarios ni roles dentro de la app.
