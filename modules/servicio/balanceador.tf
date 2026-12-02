# ─── BALANCEADOR DE APLICACIÓN (ALB) ───
# Recibe HTTP, revisa la salud del servidor y le reenvía las peticiones.
# Es de APLICACIÓN porque entiende HTTP: rutas, códigos de respuesta y una salud por HTTP.
# Un balanceador de RED (NLB) solo vería conexiones TCP: no sabría qué es /salud ni un 500.

locals {
  # Los nombres de balanceador y grupo de destino admiten 32 caracteres como máximo.
  nombre_corto = trimsuffix(substr("${var.nombre}-${var.entorno}", 0, 32), "-")
}

resource "aws_lb" "servicio" {
  name               = local.nombre_corto
  load_balancer_type = "application"
  internal           = false
  security_groups    = [aws_security_group.balanceador.id]
  subnets            = data.aws_subnets.todas.ids

  # Descarta peticiones con cabeceras mal formadas antes de que lleguen a la app.
  drop_invalid_header_fields = true
}

# El grupo de destino: a quién se reenvía y cómo se decide si está sano.
resource "aws_lb_target_group" "servidor" {
  name        = local.nombre_corto
  port        = 80
  protocol    = "HTTP"
  target_type = "instance"
  vpc_id      = data.aws_vpc.por_defecto.id

  # Si el servidor sale del grupo, espera 10 s a que terminen las peticiones en curso.
  deregistration_delay = 10

  # La MISMA ruta de salud del Encuentro 6. Pregunta "¿estás vivo?", no "¿haces tu trabajo?".
  health_check {
    path                = var.ruta_salud
    matcher             = "200"
    interval            = 10
    timeout             = 5
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_target_group_attachment" "servidor" {
  target_group_arn = aws_lb_target_group.servidor.arn
  target_id        = aws_instance.servidor.id
  port             = 80
}

# Sin HTTPS: necesitaría un dominio y un certificado (ver "Qué NO demuestra" en el README).
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.servicio.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.servidor.arn
  }
}
