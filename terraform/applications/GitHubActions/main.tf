data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

data "aws_iam_policy_document" "github_actions_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [aws_iam_openid_connect_provider.github.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringLike"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:${var.repository_owner}/${var.repository_name}:*"]
    }
  }
}

resource "aws_iam_openid_connect_provider" "github" {
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]

  lifecycle {
    precondition {
      condition     = data.aws_caller_identity.current.account_id == var.account_id
      error_message = "GitHub Actions resources must be created in the configured AWS account."
    }
  }
}

resource "aws_iam_role" "github_actions" {
  name               = "edp-github-actions-terraform-role"
  assume_role_policy = data.aws_iam_policy_document.github_actions_trust.json
  description        = "Allows the configured GitHub repository to manage approved EDP Terraform infrastructure through OIDC."
}

data "aws_iam_policy_document" "github_actions_permissions" {
  statement {
    sid       = "ListTerraformStatePrefix"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = ["arn:aws:s3:::${var.state_bucket_name}"]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = [var.state_key, "${var.state_key}.tflock"]
    }
  }

  statement {
    sid       = "ReadWriteTerraformState"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["arn:aws:s3:::${var.state_bucket_name}/${var.state_key}"]
  }

  statement {
    sid       = "ManageTerraformStateLock"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject"]
    resources = ["arn:aws:s3:::${var.state_bucket_name}/${var.state_key}.tflock"]
  }

  # Describe APIs used by the App1 data sources and provider refresh do not
  # support resource-level authorization.
  # IAM permissions required for Terraform to refresh and manage the
  # GitHub OIDC provider, execution role, policy, and role-policy attachment.
  statement {
    sid    = "ManageGitHubOIDCProvider"
    effect = "Allow"
    actions = [
      "iam:GetOpenIDConnectProvider",
      "iam:CreateOpenIDConnectProvider",
      "iam:DeleteOpenIDConnectProvider",
      "iam:UpdateOpenIDConnectProviderThumbprint",
      "iam:AddClientIDToOpenIDConnectProvider",
      "iam:RemoveClientIDFromOpenIDConnectProvider",
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:oidc-provider/token.actions.githubusercontent.com"
    ]
  }

  statement {
    sid    = "ManageGitHubActionsRole"
    effect = "Allow"
    actions = [
      "iam:GetRole",
      "iam:CreateRole",
      "iam:DeleteRole",
      "iam:UpdateRole",
      "iam:UpdateAssumeRolePolicy",
      "iam:ListRoleTags",
      "iam:TagRole",
      "iam:UntagRole",
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:role/edp-github-actions-terraform-role"
    ]
  }

  statement {
    sid    = "ManageGitHubActionsPolicy"
    effect = "Allow"
    actions = [
      "iam:GetPolicy",
      "iam:GetPolicyVersion",
      "iam:ListPolicyVersions",
      "iam:CreatePolicy",
      "iam:DeletePolicy",
      "iam:CreatePolicyVersion",
      "iam:DeletePolicyVersion",
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:policy/edp-github-actions-terraform-state"
    ]
  }

  statement {
    sid    = "ManageGitHubActionsRolePolicyAttachment"
    effect = "Allow"
    actions = [
      "iam:ListAttachedRolePolicies",
      "iam:AttachRolePolicy",
      "iam:DetachRolePolicy",
    ]
    resources = [
      "arn:aws:iam::${var.account_id}:role/edp-github-actions-terraform-role",
      "arn:aws:iam::${var.account_id}:policy/edp-github-actions-terraform-state",
    ]
  }

  # Broad IAM permissions for this learning environment. This allows the
  # Terraform execution role to read and manage IAM resources without
  # repeatedly adding individual IAM API actions as provider refresh requires them.
  statement {
    sid       = "ManageIAMBroadly"
    effect    = "Allow"
    actions   = ["iam:*"]
    resources = ["*"]
  }

  statement {
    sid    = "ReadApp1EC2Configuration"
    effect = "Allow"
    actions = [
      "ec2:DescribeImages",
      "ec2:DescribeVpcs",
      "ec2:DescribeSubnets",
      "ec2:DescribeSecurityGroups",
      "ec2:DescribeLaunchTemplates",
      "ec2:DescribeLaunchTemplateVersions",
      "ec2:DescribeTags",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageApp1SecurityGroups"
    effect = "Allow"
    actions = [
      "ec2:CreateSecurityGroup",
      "ec2:DeleteSecurityGroup",
      "ec2:AuthorizeSecurityGroupIngress",
      "ec2:RevokeSecurityGroupIngress",
      "ec2:AuthorizeSecurityGroupEgress",
      "ec2:RevokeSecurityGroupEgress",
      "ec2:CreateTags",
      "ec2:DeleteTags",
    ]
    resources = ["arn:aws:ec2:${data.aws_region.current.name}:${var.account_id}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/env"
      values   = ["dev"]
    }

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/co_name"
      values   = ["ftech"]
    }

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/Name"
      values   = ["ftech-dev-app1-sg", "ftech-dev-app1-alb-sg"]
    }
  }

  statement {
    sid    = "CreateTaggedApp1SecurityGroups"
    effect = "Allow"
    actions = [
      "ec2:CreateSecurityGroup",
      "ec2:CreateTags",
    ]
    resources = ["arn:aws:ec2:${data.aws_region.current.name}:${var.account_id}:security-group/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/env"
      values   = ["dev"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/co_name"
      values   = ["ftech"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/Name"
      values   = ["ftech-dev-app1-sg", "ftech-dev-app1-alb-sg"]
    }
  }

  statement {
    sid    = "ManageApp1LaunchTemplates"
    effect = "Allow"
    actions = [
      "ec2:CreateLaunchTemplate",
      "ec2:CreateLaunchTemplateVersion",
      "ec2:ModifyLaunchTemplate",
      "ec2:DeleteLaunchTemplate",
      "ec2:DeleteLaunchTemplateVersions",
      "ec2:CreateTags",
      "ec2:DeleteTags",
    ]
    resources = ["arn:aws:ec2:${data.aws_region.current.name}:${var.account_id}:launch-template/*"]

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/env"
      values   = ["dev"]
    }

    condition {
      test     = "StringEquals"
      variable = "ec2:ResourceTag/co_name"
      values   = ["ftech"]
    }

    condition {
      test     = "StringLike"
      variable = "ec2:ResourceTag/Name"
      values   = ["ftech-dev-app1-*"]
    }
  }

  statement {
    sid    = "CreateTaggedApp1LaunchTemplates"
    effect = "Allow"
    actions = [
      "ec2:CreateLaunchTemplate",
      "ec2:CreateTags",
    ]
    resources = ["arn:aws:ec2:${data.aws_region.current.name}:${var.account_id}:launch-template/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/env"
      values   = ["dev"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:RequestTag/co_name"
      values   = ["ftech"]
    }

    condition {
      test     = "StringLike"
      variable = "aws:RequestTag/Name"
      values   = ["ftech-dev-app1-*"]
    }
  }

  statement {
    sid    = "ReadApp1LoadBalancingConfiguration"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:DescribeLoadBalancers",
      "elasticloadbalancing:DescribeListeners",
      "elasticloadbalancing:DescribeTargetGroups",
      "elasticloadbalancing:DescribeTags",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageApp1LoadBalancer"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:CreateLoadBalancer",
      "elasticloadbalancing:DeleteLoadBalancer",
      "elasticloadbalancing:ModifyLoadBalancerAttributes",
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags",
    ]
    resources = ["arn:aws:elasticloadbalancing:${data.aws_region.current.name}:${var.account_id}:loadbalancer/app/ftech-dev-app1-alb/*"]
  }

  statement {
    sid    = "ManageApp1TargetGroup"
    effect = "Allow"
    actions = [
      "elasticloadbalancing:CreateTargetGroup",
      "elasticloadbalancing:DeleteTargetGroup",
      "elasticloadbalancing:ModifyTargetGroup",
      "elasticloadbalancing:ModifyTargetGroupAttributes",
      "elasticloadbalancing:AddTags",
      "elasticloadbalancing:RemoveTags",
    ]
    resources = ["arn:aws:elasticloadbalancing:${data.aws_region.current.name}:${var.account_id}:targetgroup/ftech-dev-app1-alb-tg/*"]
  }

  statement {
    sid     = "ManageApp1Listener"
    effect  = "Allow"
    actions = ["elasticloadbalancing:CreateListener", "elasticloadbalancing:DeleteListener", "elasticloadbalancing:ModifyListener"]
    resources = [
      "arn:aws:elasticloadbalancing:${data.aws_region.current.name}:${var.account_id}:listener/app/ftech-dev-app1-alb/*/*",
      "arn:aws:elasticloadbalancing:${data.aws_region.current.name}:${var.account_id}:loadbalancer/app/ftech-dev-app1-alb/*",
    ]
  }

  statement {
    sid    = "ReadApp1AutoScalingConfiguration"
    effect = "Allow"
    actions = [
      "autoscaling:DescribeAutoScalingGroups",
      "autoscaling:DescribeTags",
      "autoscaling:DescribeLaunchConfigurations",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ManageApp1AutoScalingGroup"
    effect = "Allow"
    actions = [
      "autoscaling:CreateAutoScalingGroup",
      "autoscaling:UpdateAutoScalingGroup",
      "autoscaling:DeleteAutoScalingGroup",
      "autoscaling:CreateOrUpdateTags",
      "autoscaling:DeleteTags",
      "autoscaling:SetDesiredCapacity",
      "autoscaling:AttachLoadBalancerTargetGroups",
      "autoscaling:DetachLoadBalancerTargetGroups",
    ]
    resources = ["arn:aws:autoscaling:${data.aws_region.current.name}:${var.account_id}:autoScalingGroup:*:autoScalingGroupName/ftech-dev-app1"]
  }
}

resource "aws_iam_policy" "github_actions" {
  name        = "edp-github-actions-terraform-state"
  description = "Allows Terraform state access and scoped management of the GitHub OIDC, execution role, IAM policy, and App1 infrastructure."
  policy      = data.aws_iam_policy_document.github_actions_permissions.json
}

resource "aws_iam_role_policy_attachment" "github_actions" {
  role       = aws_iam_role.github_actions.name
  policy_arn = aws_iam_policy.github_actions.arn
}

# Administrator access for this development/learning execution role.
# Replace with a scoped policy before using this role in production.
resource "aws_iam_role_policy_attachment" "administrator_access" {
  role       = aws_iam_role.github_actions.name
  policy_arn = "arn:aws:iam::aws:policy/AdministratorAccess"
}
