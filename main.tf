# Plain HTTP, not HTTPS: see README, "Why plain HTTP".
resource "aws_route53_health_check" "homeserver" {
  fqdn              = var.fqdn
  port              = 80
  type              = "HTTP"
  resource_path     = "/"
  failure_threshold = 3
  request_interval  = 30

  tags = {
    Name = "homeserver-reachability"
  }
}

# Unencrypted on purpose: see README, "Why us-east-1, and why the topic is unencrypted".
#trivy:ignore:AVD-AWS-0095
resource "aws_sns_topic" "alerts" {
  name = "homeserver-health-alerts"
}

resource "aws_sns_topic_subscription" "email" {
  topic_arn = aws_sns_topic.alerts.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

resource "aws_cloudwatch_metric_alarm" "homeserver_unreachable" {
  alarm_name        = "homeserver-unreachable"
  alarm_description = "${var.fqdn} (home network) is not responding to HTTP health checks"

  namespace   = "AWS/Route53"
  metric_name = "HealthCheckStatus"
  dimensions = {
    HealthCheckId = aws_route53_health_check.homeserver.id
  }

  statistic           = "Minimum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "LessThanThreshold"

  alarm_actions = [aws_sns_topic.alerts.arn]
  ok_actions    = [aws_sns_topic.alerts.arn]
}
