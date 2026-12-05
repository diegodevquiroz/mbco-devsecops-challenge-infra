# Variables no sensibles de producción (versionadas). Los object IDs son la salida de bootstrap/bootstrap.sh:
# no son secretos, pero sin valores reales la validación de variables.tf rechaza el plan.
location            = "brazilsouth"
resource_group_name = "rg-mbco-reto"
cluster_name        = "aks-mbco-reto"
app_namespace       = "mbco-reto-ns"

release_principal_object_id = "7df162c0-b66a-4bdf-a675-0d290acd0a40"
deploy_principal_object_id  = "32294b22-ae78-4362-87c4-cf98f8468079"

# Opcional: object IDs de usuarios/grupos administradores del clúster.
#RUN
#az ad signed-in-user show \
#  --query "{userPrincipalName:userPrincipalName, objectId:id}" \
#  -o table

cluster_admin_object_ids = [
    "bc0c82ec-de3a-46e5-8a37-5de00f643bb1"
]
