# ─── EL SERVIDOR ───
# Una máquina con Docker lista para recibir versiones. Terraform crea la MÁQUINA;
# qué versión de la app corre ahí lo decide el flujo de despliegue (GitHub Actions + SSM).

# La imagen de Amazon Linux 2023 que AWS publica como "la actual". Un parámetro público da UNA
# respuesta; buscar "la más reciente" por nombre puede empatar entre variantes de kernel.
data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_instance" "servidor" {
  ami                    = data.aws_ssm_parameter.al2023.insecure_value
  instance_type          = var.tipo_instancia
  subnet_id              = sort(data.aws_subnets.zona.ids)[0]
  vpc_security_group_ids = [aws_security_group.servidor.id]
  iam_instance_profile   = aws_iam_instance_profile.servidor.name

  # Tiene IP pública para SALIR a AWS por 443 (la red por defecto no tiene otra salida).
  # Tener IP pública no es estar expuesto: decide el grupo de seguridad. Ver red.tf.
  associate_public_ip_address = true

  # Solo instala Docker. No trae ninguna versión de la app: esa llega con el primer despliegue.
  user_data                   = file("${path.module}/user_data.sh")
  user_data_replace_on_change = true

  metadata_options {
    http_tokens = "required"
  }
  root_block_device {
    volume_size = 8
    volume_type = "gp3"
    encrypted   = true
  }

  tags = {
    Name = "${var.nombre}-${var.entorno}"
  }

  # Si AWS publica una imagen nueva, NO reemplaza el servidor (ni sus datos): la toma el próximo apply desde cero.
  lifecycle {
    ignore_changes = [ami]
  }
}
