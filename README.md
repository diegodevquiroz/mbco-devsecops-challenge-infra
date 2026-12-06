# miBanco Reto DevSecOps: Infraestructura

## 1. Objetivo

Este repositorio crea y mantiene con Terraform la infraestructura Azure del reto:
- Red.
- ACR.
- AKS `aks-mbco-reto`.
- Roles RBAC.
- El bootstrap del clúster: Ingress NGINX, Argo CD (GitOps) y el namespace `mbco-reto-ns` con Pod Security `restricted`.

Ninguna operación contra Azure es automática. Plan, apply y destroy se lanzan a mano y el apply y el destroy requieren aprobación.

Los workflows no tienen lógica propia: llaman a los reusables de la plataforma [`mbco-devsecops-challenge-workflows`](https://github.com/diegodevquiroz/mbco-devsecops-challenge-workflows) (`@main`).

## 2. Arquitectura

| Repositorio | Responsabilidad |
|---|---|
| **`mbco-devsecops-challenge-infra`** (este) | Terraform, bootstrap de Azure (state + identidades OIDC) y bootstrap del clúster |
| [`mbco-devsecops-challenge-app`](https://github.com/diegodevquiroz/mbco-devsecops-challenge-app) | Código, `Dockerfile`, CI y release de la imagen a ACR |
| `mbco-devsecops-challenge-deploy` | Chart Helm y despliegue a AKS |
| [`mbco-devsecops-challenge-workflows`](https://github.com/diegodevquiroz/mbco-devsecops-challenge-workflows) | Plataforma: reusable workflows, composite actions y plantillas |

```mermaid
flowchart TD
    OP[Operador] -->|Run workflow: plan / apply / destroy| INFRA[infra.yml]
    PR[Pull Request] -->|fmt · validate · Checkov| INFRA
    INFRA --> TF[Reusable terraform-apply]
    TF --> OIDC[OIDC Infrastructure Identity<br/>environment:infrastructure-plan / infrastructure]
    OIDC --> ENTRA[Microsoft Entra ID]
    TF -->|plan con cambios| APPROVAL[Environment infrastructure<br/>Required Reviewers]
    APPROVAL --> APPLY[apply del plan guardado]
    APPLY --> RES[Azure<br/>RG · VNet · ACR · AKS · RBAC]
    APPLY --> BOOT[Reusable aks-bootstrap<br/>kubectl get nodes · Ingress NGINX · Argo CD · namespace]
    TF <--> ST[(Storage<br/>tfstate · tfplan)]
```

## 3. Estructura

```text
.github/
  dependabot.yml            # providers de Terraform y SHAs de actions
  workflows/infra.yml       # PR: validate + Checkov · manual: plan/apply/destroy + bootstrap AKS
backend.tf providers.tf versions.tf main.tf locals.tf variables.tf
networking.tf acr.tf aks.tf rbac.tf outputs.tf
production.tfvars           # única fuente de variables (no sensibles, versionadas)
bootstrap/bootstrap.sh      # configuración única: state, identidades OIDC y roles
argocd/                     # gobierno de Argo CD (lo aplica el bootstrap)
  projects.yaml             #   AppProjects: default bloqueado, platform, mbco-reto
  root-app.yaml             #   Application raíz platform-apps -> argocd/applications del repo deploy
```

## 4. Workflow

| Evento | Qué hace | Credenciales |
|---|---|---|
| Pull request a `main` | `terraform fmt` + `validate` y Checkov (`terraform`) | Ninguna |
| *Run workflow* → `plan` | Plan con el state remoto; resumen en el job | Infrastructure (`infrastructure-plan`) |
| *Run workflow* → `apply` | Plan → ⏸ aprobación `infrastructure` → `apply tfplan` → bootstrap de AKS | Infrastructure |
| *Run workflow* → `destroy` | `plan -destroy` → ⏸ aprobación `infrastructure` → apply | Infrastructure |

El workflow declara `permissions: {}` arriba y permisos mínimos por job. Usa `concurrency: infrastructure`, que nunca cancela un run en curso. No hay ningún apply en push.

## 5. Terraform

Crea:
- `rg-mbco-reto`.
- VNet/subnet.
- ACR Basic con admin deshabilitado.
- AKS `aks-mbco-reto`, con:
  - Azure CNI Overlay + Cilium.
  - Cuentas locales deshabilitadas.
  - Entra ID + Azure RBAC.
  - OIDC issuer y Azure Policy.
- AcrPull para la identidad kubelet.
- Los roles de `rbac.tf`.

**State:**
- Backend `azurerm` en el storage creado por `bootstrap.sh` (contenedor `tfstate`, key `mbco-reto/aks.tfstate`).
- Autenticación Entra ID (`use_oidc`, `use_azuread_auth`); el storage no admite shared keys.
- Locking por lease del blob.
- Versionado y soft delete de 30 días.

**Plan revisado:**
- Se aplica exactamente el plan aprobado. Si el state cambió desde el plan, Terraform lo rechaza (*stale plan*).
- El plan binario se guarda en el contenedor `tfplan` y no como artefacto, porque los artefactos de un repo público son descargables.
- Se borra tras un apply exitoso.

**Nunca se versionan** el state ni los planes (ver `.gitignore`).

**Variables:** `production.tfvars` es la única fuente, la usan el pipeline y las ejecuciones locales. No hay `terraform.tfvars`: la suscripción sale de `ARM_SUBSCRIPTION_ID` o de la sesión de `az`. Plan local de solo lectura:

```bash
terraform init -backend-config="resource_group_name=rg-mbco-tfstate" -backend-config="storage_account_name=<TFSTATE_STORAGE_ACCOUNT>"
terraform plan -var-file=production.tfvars
```

## 6. Azure

| Recurso | Nombre | Creado por |
|---|---|---|
| Storage del state | `TFSTATE_STORAGE_ACCOUNT` en `rg-mbco-tfstate` | `bootstrap.sh` |
| Identidades OIDC | `gh-mbco-reto-{infra,release,deploy}` | `bootstrap.sh` |
| Resource Group | `rg-mbco-reto` (brazilsouth) | Terraform |
| ACR | `acrmbcoreto<sufijo>` | Terraform |
| AKS | `aks-mbco-reto` (1 nodo `Standard_D2s_v4`) | Terraform |
| Ingress NGINX | chart 4.15.1, namespace `ingress-nginx`; IP pública Standard estática creada por su Service `LoadBalancer` | `aks-bootstrap` |
| FQDN público | `mbco-reto-app.brazilsouth.cloudapp.azure.com` (DNS label sobre la IP del Ingress) | `aks-bootstrap` |
| Argo CD | chart 10.20.4 (v3.6.4), namespace `argocd`, UI en `/argocd` del Ingress | `aks-bootstrap` |
| Namespace | `mbco-reto-ns` (Pod Security `restricted`) | `aks-bootstrap` |

## 7. OIDC y Federated Credentials

GitHub Actions → token OIDC (`id-token: write`) → Microsoft Entra ID (Workload Identity Federation) → token de acceso temporal → Azure. No existen `AZURE_CLIENT_SECRET`, contraseñas ni kubeconfigs guardados en GitHub.

Cada identidad confía solo en el repo y el contexto que la usa:

| Identidad | Repo | Subject |
|---|---|---|
| `gh-mbco-reto-infra` | `mbco-devsecops-challenge-infra` | `environment:infrastructure` y `environment:infrastructure-plan` |
| `gh-mbco-reto-release` | `mbco-devsecops-challenge-app` | `ref:refs/heads/main` |
| `gh-mbco-reto-deploy` | `mbco-devsecops-challenge-app` (pasará a `-deploy`) | `environment:production` |

GitHub emite el subject con los IDs inmutables del owner y del repo: `repo:<owner>@<id>/<repo>@<id>:<contexto>`. Así, un repo borrado y recreado con el mismo nombre no hereda la confianza.

`bootstrap.sh` hace tres cosas con las identidades:
- Obtiene esos IDs de la API de GitHub.
- Borra las credenciales cuyo subject ya no se usa.
- Si encuentra identidades con el nombre anterior (`gh-mbco-devsecops-challenge-app-*`), las renombra sin cambiar sus client IDs ni object IDs.

Issuer `https://token.actions.githubusercontent.com`, audience `api://AzureADTokenExchange`.

## 8. RBAC

| Identidad | Azure | Kubernetes (Azure RBAC) |
|---|---|---|
| Release | `AcrPush` + `Reader` sobre el ACR | — |
| Deploy | `AKS Cluster User Role`: solo obtiene el kubeconfig | `AKS RBAC Writer` **solo en `mbco-reto-ns`** |
| Infrastructure | `Contributor` (suscripción), `Storage Blob Data Contributor` (state), `RBAC Administrator` **restringido por ABAC** | `AKS RBAC Cluster Admin` (bootstrap) |
| Kubelet de AKS | `AcrPull` sobre el ACR | — |

La condición ABAC limita a la identidad de infraestructura: solo puede asignar o quitar AcrPull, AcrPush, Reader, AKS Cluster User, AKS RBAC Writer y AKS RBAC Cluster Admin. Nunca Owner ni otros roles.

## 9. Configuración de GitHub

**Variables** de este repo (*Settings › Secrets and variables › Actions › Variables › New repository variable*). Son identificadores, no secretos, y las imprime `bootstrap.sh`:

| Variable | Uso |
|---|---|
| `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` | Login OIDC |
| `AZURE_INFRA_CLIENT_ID` | Identidad de infraestructura |
| `TFSTATE_RESOURCE_GROUP`, `TFSTATE_STORAGE_ACCOUNT` | Backend del state y planes |

**Environments**, restringidos a la rama `main` (*Deployment branches*):

| Environment | Reviewers | Para qué |
|---|---|---|
| `infrastructure-plan` | No | Fija el subject OIDC del plan y del bootstrap idempotente |
| `infrastructure` | **Sí** | Aprobar apply y destroy |

`production.tfvars` lleva además `release_principal_object_id` y `deploy_principal_object_id`. Los imprime `bootstrap.sh` y la validación de Terraform rechaza los valores que no sean GUID.

## 10. Primer apply

1. Crear el repo en GitHub y hacer push de `main`.
2. Ejecutar el bootstrap con permisos de Owner. Es idempotente:
   ```bash
   az login && az account set --subscription <SUBSCRIPTION_ID>
   TFSTATE_STORAGE_ACCOUNT=<nombre-unico> ./bootstrap/bootstrap.sh
   ```
   Si la API de GitHub responde 403 por el límite de llamadas, exportar antes un `GITHUB_TOKEN` de solo lectura.
3. Crear las variables y los environments de la sección 9.
4. *Actions › Infrastructure › Run workflow* → `plan`. Revisar el resumen.
5. *Run workflow* → `apply`, aprobar `infrastructure` y verificar el resumen `AKS bootstrap`.
6. Copiar el output `acr_login_server` como variable `ACR_LOGIN_SERVER` en el repo de la app.

## 11. Argo CD

Lo instala el job `AKS bootstrap` tras cada apply. Se configura en `infra.yml`:

| Input | Valor | Efecto |
|---|---|---|
| `argocd-chart-version` | `10.20.4` (Argo CD v3.6.4) | Versión instalada. Vacío = sin Argo CD |
| `argocd-public` | `true` | UI en `https://<IP del Ingress>/argocd`. `false` = sin Ingress, solo port-forward |
| `argocd-allowed-cidrs` | `''` | IPs permitidas en la UI pública (p. ej. `203.0.113.10/32`). Vacío = cualquier IP |
| `argocd-apps-path` | `argocd` | Carpeta de este repo con el gobierno de Argo CD; el bootstrap la aplica con `kubectl apply -n argocd`. Vacío = no aplica nada |

Cambiar un valor y lanzar `apply` aplica el cambio; con `false` el bootstrap borra el Ingress.

**Acceso:**
- URL: `https://<FQDN>/argocd` (o la IP). Ambos aparecen en el resumen del job `AKS bootstrap`. El navegador avisa del certificado porque NGINX usa uno autofirmado (no hay dominio).
- Usuario: `admin`.
- Contraseña: la genera Argo CD al instalarse y la guarda en el secret `argocd-initial-admin-secret`. No está en GitHub ni en este repo.

```bash
az aks get-credentials -g rg-mbco-reto -n aks-mbco-reto && kubelogin convert-kubeconfig -l azurecli
kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d; echo
```

Leerla requiere tu object ID en `cluster_admin_object_ids` de `production.tfvars` y un apply. Con `argocd-public: false`, la UI queda en `https://localhost:8080` tras `kubectl -n argocd port-forward svc/argocd-server 8080:443`.

**Aplicaciones (GitOps):** este repo solo contiene el **gobierno**; los servicios se dan de alta en el [repo deploy](https://github.com/diegodevquiroz/mbco-devsecops-challenge-deploy).

| Archivo | Qué hace |
|---|---|
| `projects.yaml` | `default` bloqueado (sin repos ni destinos). `platform`: solo objetos `Application` en `argocd` desde el repo deploy. `mbco-reto`: repos deploy y app, solo el namespace `mbco-reto-ns` (lo crea el bootstrap con Pod Security `restricted`) y solo los kinds del chart `standard-app` más `ReplicaSet` y `Pod` para verlos en el árbol y leer logs (sin Secrets, RBAC ni recursos de clúster); roles `developer` (lectura y logs) y `operator` con grupos de Entra ID como placeholder |
| `root-app.yaml` | Application `platform-apps` (app of apps): sincroniza `argocd/applications/` del repo deploy en `main`. `selfHeal` sí, `prune` no: borrar un archivo por error no elimina una aplicación |

Cada `Application` del repo deploy combina el chart `standard-app` (fijado por tag `standard-app-vX.Y.Z`) con `deploy/deploy.yaml` del repo de la app (*multiple sources*). Los repos son públicos, así que Argo CD no necesita credenciales de Git; para repos privados, ver `docs/argocd-integration.md` del repo deploy. Un repo de aplicación nuevo requiere añadirlo a `sourceRepos` de los AppProjects (PR aquí + apply).

**Después del primer acceso:** cambiar la contraseña de `admin` (*User Info › Update Password*) y borrar el secret inicial con `kubectl -n argocd delete secret argocd-initial-admin-secret`.

**Seguridad:** con la UI pública, `admin` es una cuenta compartida sin MFA y Argo CD tiene permisos sobre todo el clúster. Conviene limitar `argocd-allowed-cidrs` a tu IP. Para producción: SSO con Entra ID (OIDC), cuenta `admin` deshabilitada y dominio con TLS válido.

## 12. DNS público (FQDN)

```mermaid
flowchart LR
    U((Usuario)) -->|mbco-reto-app.brazilsouth.cloudapp.azure.com| DNS[Azure DNS<br/>cloudapp.azure.com]
    DNS -->|A| PIP[IP pública Standard estática<br/>Service LoadBalancer]
    PIP --> LB[Azure Load Balancer] --> NGINX[Ingress NGINX]
    NGINX -->|/argocd| ARGO[argocd-server]
    NGINX -->|/mibanco → /| SVC[Service] --> PODS[Pods]
```

**Cómo se genera:**
- La IP pública no la crea Terraform: la crea el Service `LoadBalancer` de Ingress NGINX en el resource group `MC_…`.
- El bootstrap declara la anotación `service.beta.kubernetes.io/azure-dns-label-name` en ese Service (valores Helm). El cloud provider de AKS pone el label en **esa misma IP**: no crea otra ni la recrea.
- Azure publica `<label>.<región>.cloudapp.azure.com`. La región sale del recurso, no se escribe en el código.
- El bootstrap lee el FQDN del recurso Azure (`dnsSettings.fqdn`) y verifica que resuelva a la IP y que el puerto 80 responda. El resultado queda en el resumen del job y en el output `ingress-fqdn` del reusable.

**Configuración** (`infra.yml`, job `bootstrap`):

| Input | Valor | Notas |
|---|---|---|
| `ingress-dns-label` | `mbco-reto-app` | Único en la región. 3-63 caracteres: minúsculas, números y guiones. Vacío = sin FQDN |

Cambiar el label y lanzar `apply` lo actualiza sobre la misma IP; el nombre anterior deja de resolver.

**Verificación:**

```bash
kubectl get svc ingress-nginx-controller -n ingress-nginx
kubectl get ingress -A
nslookup mbco-reto-app.brazilsouth.cloudapp.azure.com
curl -k https://mbco-reto-app.brazilsouth.cloudapp.azure.com/mibanco/   # la app
curl -kI https://mbco-reto-app.brazilsouth.cloudapp.azure.com/argocd/  # Argo CD
```

**API Server vs URL pública:** el FQDN del API Server de AKS (`*.hcp.brazilsouth.azmk8s.io`, salida de `az aks show --query fqdn`) es el plano de control: lo usan kubectl y Helm, protegido con Entra ID. El FQDN `cloudapp.azure.com` es el plano de datos: llega a Ingress NGINX y de ahí a las aplicaciones.

**Limitaciones:**
- El DNS no crea rutas. Sin un Ingress que coincida, NGINX responde 404. Existen el Ingress de Argo CD (`/argocd`, sin host y con el host del FQDN) y, tras el primer sync, el de la aplicación (`/mibanco` con el host del FQDN, reescrito a `/`). `/` del FQDN responde 404.
- ingress-nginx crea un *server block* por host: si una app declara el host del FQDN, las rutas sin host dejan de responder por ese nombre. Por eso el bootstrap añade al Ingress de Argo CD una regla con el host `<label>.<región>.cloudapp.azure.com` (región leída del AKS).
- No hay TLS válido: NGINX usa un certificado autofirmado. Un certificado público para `cloudapp.azure.com` requiere cert-manager con Let's Encrypt (HTTP-01).
- Si se destruye el Service (o el clúster), la IP y su label se liberan. Al recrearlos, la IP cambia pero el FQDN se mantiene si el label sigue libre.

## 13. Destrucción

1. *Actions › Infrastructure › Run workflow* → `action: destroy`.
2. Revisar el plan de destrucción en el resumen del job `Terraform plan (destroy)`.
3. Aprobar el environment `infrastructure`. Se aplica exactamente ese plan.

El storage del state y las identidades (`bootstrap.sh`) quedan fuera de Terraform y sobreviven al destroy. Para eliminarlos se hace manualmente con `az group delete -n rg-mbco-tfstate` y `az ad app delete`.

## 14. Troubleshooting

| Síntoma | Causa probable | Acción |
|---|---|---|
| `AADSTS700213` / `No matching federated identity record` | El subject no coincide: repo distinto, environment mal escrito o client ID de otra identidad | Comparar el subject del error con la sección 7 y volver a ejecutar `bootstrap.sh` |
| `bootstrap.sh`: no se pudo leer el repo en la API de GitHub | El repo no existe aún o se agotó el límite de 60 llamadas/hora | Crear el repo o exportar `GITHUB_TOKEN` |
| `terraform init` → 403 en el storage | `Storage Blob Data Contributor` propagándose o `TFSTATE_*` incorrectas | Esperar unos minutos y revisar las variables |
| Plan rechaza `*_principal_object_id` | Valores que no son GUID en `production.tfvars` | Copiar los object IDs que imprime `bootstrap.sh` |
| `Saved plan is stale` | El state cambió entre el plan y la aprobación | Volver a ejecutar el workflow |
| `Forbidden` en kubectl (bootstrap) | `AKS RBAC Cluster Admin` propagándose (~5 min) | Re-ejecutar el job `AKS bootstrap` |
| Bootstrap: `La IP … no tiene DNS label` | El label ya lo usa otra IP en la región | Elegir otro `ingress-dns-label` |
| La IP del Ingress no responde (timeout) | El NSG de la subnet (`nsg-aks`) bloquea la entrada desde Internet | Debe existir la regla `AllowIngressHttpInbound` (80/443) de `networking.tf` |
| Bootstrap sin IP de Ingress | LB de NGINX sin aprovisionar | `kubectl get svc -n ingress-nginx` y revisar los events del job |
| Argo CD no queda listo (timeout) | Falta de CPU/memoria en el nodo único | `kubectl get pods -n argocd` y `kubectl describe` del pod pendiente; subir `node_count` o el tamaño |
| `Application` en `Unknown` / `ComparisonError` | El tag del chart no existe aún en el repo deploy, o falta un PR de promoción (digest vacío) | Publicar el tag `standard-app-v1.0.0`; mergear el primer PR de promoción del repo app. `kubectl get applications -n argocd` |
| `... is not permitted in project` | Repo, namespace o kind no autorizado en el AppProject | Revisar `projects.yaml`; los cambios requieren PR + apply |

## 15. Decisiones técnicas

- **Repo de infraestructura propio:** separa el ciclo de vida de la infraestructura del de la app. Cada repo tiene sus variables, environments y una identidad OIDC que solo confía en él.
- **Ejecución solo manual:** un merge nunca cambia Azure. Cualquier cambio es un plan revisado y aprobado explícitamente.
- **Plan e identidad compartidos:** el plan corre sin aprobación (`infrastructure-plan`) con la misma identidad que el apply. Un endurecimiento posible es una cuarta identidad, solo `Reader` + state, para el plan.
- **Bootstrap de AKS sin segunda aprobación:** es idempotente y no destructivo, y solo corre tras un apply aprobado.
- **ACR Basic y AKS Free:** coste mínimo. Las funciones Premium se dejaron fuera y su skip en Checkov está justificado inline.
- **API server y ACR públicos:** los runners hospedados no tienen IPs fijas. El acceso se protege con Entra ID + Azure RBAC y sin cuentas locales. La evolución natural son runners self-hosted dentro de la VNet.
- **Argo CD en el bootstrap y no en Terraform:** Terraform no necesita credenciales del clúster (providers helm/kubernetes) y el apply queda solo para Azure. Argo CD sincroniza las apps en modelo *pull*, así que GitHub no necesita acceso de escritura al clúster para desplegar.
- **FQDN por anotación del Service y no por Terraform:** la IP la crea Kubernetes. Gestionarla con Terraform implicaría crear otra IP (cambia la dirección) y dar permisos de red extra a la identidad del clúster. La anotación aplica el label sobre la IP existente, es declarativa (valores Helm) y no requiere permisos nuevos. Por eso no hay outputs de Terraform para el FQDN: el recurso no pertenece al state.
- **Ingress NGINX:** lo exige el reto. El proyecto upstream está retirado y el chart va fijado en 4.15.1. A futuro conviene migrar a Gateway API o a *application routing* de AKS.
