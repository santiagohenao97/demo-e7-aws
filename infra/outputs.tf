output "url" {
  description = "La entrada del servicio: el balanceador."
  value       = module.servicio.url
}

output "url_directa" {
  description = "El servidor sin balanceador. Solo responde si acceso_directo = true."
  value       = module.servicio.url_directa
}

output "id_instancia" {
  value = module.servicio.id_instancia
}

output "ruta_secretos" {
  value = module.servicio.ruta_secretos
}

output "grupo_destino" {
  value = module.servicio.grupo_destino
}
