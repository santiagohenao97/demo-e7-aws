# proyecto, region y entorno llegan en base.auto.tfvars, que se genera desde base/.
# tipo_instancia está en terraform.tfvars. acceso_cidr se pasa en el comando (-var).
# acceso_directo y permisos_amplios valen false; la demostración los pasa en true para verlos.

variable "proyecto" {
  description = "Nombre corto del proyecto (de base/)."
  type        = string
}

variable "region" {
  description = "Región de AWS (de base/)."
  type        = string
}

variable "entorno" {
  description = "Entorno (de base/)."
  type        = string
}

variable "tipo_instancia" {
  description = "Tamaño de la instancia."
  type        = string
}

variable "acceso_cidr" {
  description = "Desde dónde se entra al balanceador. Tu IP con /32: -var \"acceso_cidr=$(curl -s https://checkip.amazonaws.com)/32\""
  type        = string
}

variable "acceso_directo" {
  description = "true: el servidor también acepta tu IP sin pasar por el balanceador (la regla que sobra)."
  type        = bool
  default     = false
}

variable "permisos_amplios" {
  description = "true: la máquina puede leer cualquier parámetro de la cuenta (el permiso que sobra)."
  type        = bool
  default     = false
}
