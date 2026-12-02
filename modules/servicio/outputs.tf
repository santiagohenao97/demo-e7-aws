output "url" {
  description = "La entrada del servicio: el balanceador."
  value       = "http://${aws_lb.servicio.dns_name}"
}

output "url_directa" {
  description = "El servidor sin balanceador. Solo responde si acceso_directo = true."
  value       = "http://${aws_instance.servidor.public_ip}"
}

output "id_instancia" {
  value = aws_instance.servidor.id
}

output "ruta_secretos" {
  description = "Prefijo de Parameter Store que la máquina puede leer."
  value       = local.ruta_secretos
}

output "grupo_destino" {
  description = "ARN del grupo de destino: aws elbv2 describe-target-health --target-group-arn ..."
  value       = aws_lb_target_group.servidor.arn
}
