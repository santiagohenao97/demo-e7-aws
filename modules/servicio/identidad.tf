# ─── IDENTIDAD DE LA MÁQUINA: QUÉ PUEDE PEDIRLE A AWS ───
# La red decide por dónde viaja una petición. IAM decide si AWS la acepta.
#
#   Puede                                       No puede
#   hablar con SSM (recibir despliegues)        leer secretos de otro proyecto o entorno
#   BAJAR imágenes de SU repositorio ECR        subir imágenes, ni bajar de otro repositorio
#   leer SUS secretos: /<proyecto>/<entorno>/*  cambiar la infraestructura

data "aws_caller_identity" "actual" {}

locals {
  ruta_secretos = "/${var.nombre}/${var.entorno}/"
  arn_secretos  = "arn:aws:ssm:${data.aws_region.actual.region}:${data.aws_caller_identity.actual.account_id}:parameter${local.ruta_secretos}*"
}

data "aws_iam_policy_document" "confianza_ec2" {
  statement {
    actions = ["sts:AssumeRole"]
    principals {
      type        = "Service"
      identifiers = ["ec2.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "servidor" {
  name               = "${var.nombre}-${var.entorno}-servidor"
  assume_role_policy = data.aws_iam_policy_document.confianza_ec2.json
}

# Lo justo para que el agente de SSM reciba órdenes y abra sesiones. Sin leer parámetros.
data "aws_iam_policy_document" "agente_ssm" {
  statement {
    sid = "AgenteDeSSM"
    actions = [
      "ssm:UpdateInstanceInformation", "ssm:ListInstanceAssociations", "ssm:ListAssociations",
      "ssm:DescribeAssociation", "ssm:GetDocument", "ssm:DescribeDocument",
      "ssm:UpdateInstanceAssociationStatus", "ssm:UpdateAssociationStatus",
      "ssm:PutInventory", "ssm:PutComplianceItems",
    ]
    resources = ["*"]
  }
  statement {
    sid = "CanalesDeOrdenesYSesiones"
    actions = [
      "ssmmessages:CreateControlChannel", "ssmmessages:CreateDataChannel",
      "ssmmessages:OpenControlChannel", "ssmmessages:OpenDataChannel",
      "ec2messages:AcknowledgeMessage", "ec2messages:DeleteMessage", "ec2messages:FailMessage",
      "ec2messages:GetEndpoint", "ec2messages:GetMessages", "ec2messages:SendReply",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "agente_ssm" {
  name   = "agente-ssm"
  role   = aws_iam_role.servidor.id
  policy = data.aws_iam_policy_document.agente_ssm.json
}

data "aws_iam_policy_document" "leer_imagenes" {
  statement {
    actions   = ["ecr:GetAuthorizationToken"]
    resources = ["*"]
  }
  statement {
    actions   = ["ecr:BatchGetImage", "ecr:GetDownloadUrlForLayer", "ecr:BatchCheckLayerAvailability"]
    resources = [var.ecr_repositorio_arn]
  }
}

resource "aws_iam_role_policy" "leer_imagenes" {
  name   = "leer-imagenes"
  role   = aws_iam_role.servidor.id
  policy = data.aws_iam_policy_document.leer_imagenes.json
}

# Solo los secretos de ESTE proyecto y ESTE entorno. El de otro entorno → AccessDeniedException.
data "aws_iam_policy_document" "leer_secretos" {
  statement {
    sid       = "SoloSusSecretos"
    actions   = ["ssm:GetParameter", "ssm:GetParameters"]
    resources = [local.arn_secretos]
  }
}

resource "aws_iam_role_policy" "leer_secretos" {
  name   = "leer-secretos"
  role   = aws_iam_role.servidor.id
  policy = data.aws_iam_policy_document.leer_secretos.json
}

# EL PERMISO QUE SOBRA. La política que AWS sugiere para SSM incluye ssm:GetParameter sobre "*":
# la máquina podría leer CUALQUIER parámetro de la cuenta, de cualquier proyecto y región.
resource "aws_iam_role_policy_attachment" "permisos_amplios" {
  count = var.permisos_amplios ? 1 : 0

  role       = aws_iam_role.servidor.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "servidor" {
  name = aws_iam_role.servidor.name
  role = aws_iam_role.servidor.name
}
