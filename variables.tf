variable "allowed_web_domains" {
  description = "List of allowed domains."
  type        = list(string)
  default = [
    ".amazonaws.com",
    ".amazon.com",
  ]
}

variable "availability_mode" {
  description = "\"single\" runs one NAT instance for all private subnets. \"per_az\" runs one NAT instance, in its own Auto Scaling group, for each availability zone that has private subnets. Each instance serves the route tables of its own AZ, and also serves another AZ's route tables while that AZ has no healthy instance. per_az needs a public subnet in each of those AZs and a separate private route table per AZ, and gives each instance its own EIP when enable_eip is true."
  type        = string
  default     = "single"

  validation {
    condition     = contains(["single", "per_az"], var.availability_mode)
    error_message = "availability_mode must be one of: single, per_az."
  }
}

variable "architectures" {
  description = "Lambda function architecture."
  type        = list(string)
  default     = ["arm64"]
}

variable "detailed_monitoring" {
  description = "Whether or not to enable detailed monitoring for the EC2 instance."
  type        = bool
  default     = false
}

variable "additional_egress_rules" {
  description = "Additional egress rules to apply to the security group."
  type = map(object({
    name = optional(string)

    cidr_ipv4                    = optional(string)
    cidr_ipv6                    = optional(string)
    description                  = optional(string)
    from_port                    = optional(string)
    ip_protocol                  = optional(string, "tcp")
    prefix_list_id               = optional(string)
    referenced_security_group_id = optional(string)
    tags                         = optional(map(string), {})
    to_port                      = optional(string)
  }))
  default = {}
}

variable "additional_ingress_rules" {
  description = "Additional ingress rules to apply to the security group."
  type = map(object({
    name = optional(string)

    cidr_ipv4                    = optional(string)
    cidr_ipv6                    = optional(string)
    description                  = optional(string)
    from_port                    = optional(string)
    ip_protocol                  = optional(string, "tcp")
    prefix_list_id               = optional(string)
    referenced_security_group_id = optional(string)
    tags                         = optional(map(string), {})
    to_port                      = optional(string)
  }))
  default = {}
}

variable "enable_eip" {
  description = "Whether or not to enable a consistent elastic IP for the EC2 instances."
  type        = bool
  default     = false
}

variable "enable_spot_instance" {
  description = "Whether or not to use spot instances for the ASG."
  type        = bool
  default     = false
}

variable "on_demand_base_capacity" {
  description = "Minimum number of on-demand instances in the ASG. For a single-instance ASG, set to 1 to guarantee an on-demand instance when spot is unavailable."
  type        = number
  default     = null
}

variable "on_demand_percentage_above_base_capacity" {
  description = "Percentage of instances above the base capacity that should be on-demand. Set to 100 to fall back to on-demand when spot is unavailable."
  type        = number
  default     = null
}

variable "instance_refresh_schedule" {
  description = "EventBridge Scheduler cron expression for the instance refresh that replaces each NAT instance with one on the current Amazon Linux 2023 AMI, and so current squid and iptables packages. The minute and hour fields must be plain numbers. In per_az mode each AZ's refresh starts instance_refresh_az_offset_minutes after the previous AZ's. Null turns the schedule off."
  type        = string
  default     = "cron(0 3 ? * SUN *)"

  validation {
    condition = var.instance_refresh_schedule == null || can(regex(
      "^cron\\(([0-5]?[0-9]) ([01]?[0-9]|2[0-3]) (\\? [^ ]+ [^ ?][^ ]*|[^ ?][^ ]* [^ ]+ \\?) [^ ]+\\)$",
      var.instance_refresh_schedule,
    ))
    error_message = "instance_refresh_schedule must be null or a six-field cron() expression with a single number in the minute and hour fields and ? in exactly one of the day-of-month and day-of-week fields, for example \"cron(0 3 ? * SUN *)\"."
  }
}

variable "instance_refresh_schedule_timezone" {
  description = "IANA time zone of instance_refresh_schedule."
  type        = string
  default     = "Australia/Sydney"
  nullable    = false
}

variable "instance_refresh_az_offset_minutes" {
  description = "In per_az mode, the minutes between the start of one AZ's scheduled instance refresh and the next, so that the AZs are never replaced at the same time. A refresh can take about 20 minutes when the launch and termination hooks wait to their timeouts."
  type        = number
  default     = 60

  validation {
    condition     = var.instance_refresh_az_offset_minutes >= 30 && floor(var.instance_refresh_az_offset_minutes) == var.instance_refresh_az_offset_minutes
    error_message = "instance_refresh_az_offset_minutes must be a whole number of at least 30."
  }

  nullable = false
}

variable "instance_type" {
  description = "The instance type to use for the ASG. Also used as the primary instance type in the mixed instances policy."
  type        = string
  default     = "t4g.small"
}

variable "instance_type_overrides" {
  description = "Additional instance types for the mixed instances policy. Provides more capacity pools for spot and improves availability. When empty, only var.instance_type is used."
  type        = list(string)
  default     = []
}

variable "spot_allocation_strategy" {
  description = "Strategy for allocating spot instances. Valid values: 'capacity-optimized', 'capacity-optimized-prioritized', 'lowest-price', 'price-capacity-optimized'. Note: AWS recommends 'price-capacity-optimized' over 'lowest-price'."
  type        = string
  default     = "price-capacity-optimized"

  validation {
    condition     = contains(["capacity-optimized", "capacity-optimized-prioritized", "lowest-price", "price-capacity-optimized"], var.spot_allocation_strategy)
    error_message = "spot_allocation_strategy must be one of: capacity-optimized, capacity-optimized-prioritized, lowest-price, price-capacity-optimized."
  }
}

variable "spot_instance_pools" {
  description = "Number of spot instance pools across which to allocate instances. Used only when enable_spot_instance is true and spot_allocation_strategy is 'lowest-price'; ignored otherwise. When null or 0, AWS uses its default of 2."
  type        = number
  default     = null
}

variable "capacity_rebalance" {
  description = "Whether capacity rebalancing is enabled. When true, the ASG proactively replaces spot instances that receive a rebalance recommendation."
  type        = bool
  default     = null
}

variable "name" {
  description = "The name to use for resources."
  type        = string
  default     = "nat"
}

variable "private_subnet_ids" {
  description = "List of private subnet ID's in the VPC."
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "List of public subnet ID's to deploy the ASG to."
  type        = list(string)
}

variable "tags" {
  description = "Tags to apply to the resources."
  type        = map(string)
  default     = {}
}

variable "vpc_id" {
  description = "The ID of the VPC to deploy the NAT instance/squid proxy to."
  type        = string
}
