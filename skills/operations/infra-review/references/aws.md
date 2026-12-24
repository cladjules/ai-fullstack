# AWS Checks

Read-only commands for the checks in `../SKILL.md`. Add `--profile <name> --region <region>` to every call, and repeat regional calls for each region in scope. Each command narrows its output with `--query`; keep it that way, because several of these APIs also return environment variables and connection settings.

Start from the IaC. Use these calls to confirm what is live, to find resources that are live but not in code, and to read history (backups, restores, failovers) that IaC cannot show.

## Before Anything

```bash
aws sts get-caller-identity                     # account and role: name them back to the user
aws ec2 describe-availability-zones \
  --query 'AvailabilityZones[].[ZoneName,ZoneId]' --output table
```

AZ names such as `us-east-1a` map to different physical zones in different accounts. Compare by `ZoneId` when the system spans accounts.

To find live resources that are not in code, use `aws resourcegroupstaggingapi get-resources` (tagged resources only) or, when AWS Config is already enabled, `aws configservice list-discovered-resources --resource-type <type>`.

## Network

```bash
aws ec2 describe-subnets --filters Name=vpc-id,Values=<vpc> \
  --query 'Subnets[].[SubnetId,AvailabilityZone,MapPublicIpOnLaunch]' --output table
aws ec2 describe-nat-gateways --filter Name=vpc-id,Values=<vpc> Name=state,Values=available \
  --query 'NatGateways[].[NatGatewayId,SubnetId]' --output table
aws ec2 describe-route-tables --filters Name=vpc-id,Values=<vpc> \
  --query 'RouteTables[].{subnets:Associations[].SubnetId,nat:Routes[?NatGatewayId].NatGatewayId}'
```

- Every tier has subnets in at least two AZs.
- Private subnets in each AZ route to a NAT gateway in the same AZ. One NAT gateway serving every AZ means losing that AZ cuts outbound traffic for all of them.
- Gateway endpoints for S3 and DynamoDB keep that traffic off the NAT gateway, so it is one less dependency and fewer NAT data charges (`aws ec2 describe-vpc-endpoints --query 'VpcEndpoints[].[ServiceName,VpcEndpointType,RouteTableIds]'`).
- Adding or moving a NAT gateway repoints that AZ's route and drops its open outbound connections once. A new NAT address also breaks any partner allowlist on the old one. Check both before proposing the change.

**Shared account.** Run `aws sts get-caller-identity` with each environment's profile. If production and non-production return the same account, they share every account quota, and a non-production load test can use up production's concurrency, vCPU, or API limits.

## Compute

**Standalone EC2 instances** (not in an Auto Scaling group). A row with `None` in the last column is a single point of failure unless something else replaces it:

```bash
aws ec2 describe-instances --filters Name=instance-state-name,Values=running \
  --query 'Reservations[].Instances[].[InstanceId,Placement.AvailabilityZone,Tags[?Key==`Name`]|[0].Value,Tags[?Key==`aws:autoscaling:groupName`]|[0].Value]' \
  --output table
```

**Auto Scaling groups.** Minimum of two or more, at least two AZs, and `HealthCheckType` set to `ELB` when the group sits behind a load balancer (with `EC2`, an instance that stops serving still counts as healthy):

```bash
aws autoscaling describe-auto-scaling-groups \
  --query 'AutoScalingGroups[].[AutoScalingGroupName,MinSize,MaxSize,DesiredCapacity,join(`,`,AvailabilityZones),HealthCheckType]' \
  --output table
aws autoscaling describe-policies --auto-scaling-group-name <asg> \
  --query 'ScalingPolicies[].[PolicyName,PolicyType,TargetTrackingConfiguration.PredefinedMetricSpecification.PredefinedMetricType,TargetTrackingConfiguration.TargetValue]'
```

**ECS.** Desired count of two or more, subnets in at least two AZs, and `minimumHealthyPercent` that keeps capacity during deploys. Read task definitions only through `--query`, because their `environment` block holds values:

```bash
aws ecs describe-services --cluster <cluster> --services <service...> \
  --query 'services[].[serviceName,desiredCount,runningCount,deploymentConfiguration.minimumHealthyPercent,networkConfiguration.awsvpcConfiguration.subnets]'
aws application-autoscaling describe-scalable-targets --service-namespace ecs \
  --query 'ScalableTargets[].[ResourceId,MinCapacity,MaxCapacity]' --output table
aws application-autoscaling describe-scaling-policies --service-namespace ecs \
  --query 'ScalingPolicies[].[ResourceId,PolicyType,TargetTrackingScalingPolicyConfiguration.TargetValue]'
aws ecs describe-task-definition --task-definition <td> \
  --query 'taskDefinition.containerDefinitions[].[name,cpu,memory,healthCheck.command]'
```

- Terraform modules for ECS often set `ignore_changes` on `desired_count` and `task_definition`, so the code shows only the initial count. The live `desiredCount` and the autoscaling range are the truth.
- A service that must never run twice (`deploymentConfiguration` of `maximumPercent: 100` with `minimumHealthyPercent: 0`) stops its task before starting the new one, so every deploy is downtime. That can be right for a singleton; record it.
- ECS can publish service `CPUUtilization` a few minutes late. A step-scaling or fast alarm that evaluates one period with missing data treated as OK fires minutes late. Use 1 datapoint out of 3 periods with missing data treated as missing.

**EKS.** Node groups span AZs. Workloads have more than one replica, a PodDisruptionBudget, and zone spread (`topologySpreadConstraints` or anti-affinity on `topology.kubernetes.io/zone`, which you can grep for in the manifests):

```bash
aws eks describe-nodegroup --cluster-name <cluster> --nodegroup-name <ng> \
  --query 'nodegroup.[scalingConfig,subnets,capacityType]'
kubectl get deploy -A -o custom-columns=NS:.metadata.namespace,NAME:.metadata.name,REPLICAS:.spec.replicas
kubectl get pdb -A
kubectl get hpa -A
```

**Lambda.** Never call `get-function-configuration` without `--query`, because the response includes environment variables. Check that functions in a VPC use subnets in two or more AZs, that account concurrency covers peak, that reserved concurrency does not starve other functions, and that async and stream failures land somewhere:

```bash
aws lambda get-function-configuration --function-name <fn> \
  --query '[Timeout,MemorySize,VpcConfig.SubnetIds]'
aws lambda get-function-concurrency --function-name <fn>
aws lambda get-account-settings \
  --query 'AccountLimit.[ConcurrentExecutions,UnreservedConcurrentExecutions]'
aws lambda get-function-event-invoke-config --function-name <fn>   # not found = default retries, no failure destination
aws lambda list-event-source-mappings --function-name <fn> \
  --query 'EventSourceMappings[].[EventSourceArn,MaximumRetryAttempts,DestinationConfig.OnFailure.Destination,BisectBatchOnFunctionError]'
```

For SQS event sources, the dead-letter queue is set on the queue's redrive policy, not on the mapping (see Messaging).

## Load Balancing and Edge

```bash
aws elbv2 describe-load-balancers \
  --query 'LoadBalancers[].[LoadBalancerName,Type,Scheme,join(`,`,AvailabilityZones[].ZoneName)]' --output table
aws elbv2 describe-target-groups \
  --query 'TargetGroups[].[TargetGroupName,HealthCheckPath,HealthCheckIntervalSeconds,HealthyThresholdCount,UnhealthyThresholdCount]' \
  --output table
aws elbv2 describe-load-balancer-attributes --load-balancer-arn <lb> \
  --query "Attributes[?Key=='load_balancing.cross_zone.enabled']"
aws elbv2 describe-target-group-attributes --target-group-arn <tg> \
  --query "Attributes[?Key=='load_balancing.algorithm.type' || Key=='deregistration_delay.timeout_seconds']"
```

- The default `round_robin` algorithm saturates one target while others idle when request cost varies. `least_outstanding_requests` spreads that load.
- With a 30-second interval and a threshold of several checks, a new target waits a minute or more before taking traffic. A 10-second interval roughly halves the time new capacity takes to serve.

- The load balancer spans every AZ that has targets.
- Cross-zone load balancing is off by default on Network Load Balancers. With it off, an AZ with fewer healthy targets receives the same share of traffic as the others.
- Open the health-check path in the code and check what it tests. A path that queries the database marks every target unhealthy during a database blip.

**DNS, CDN, and certificates:**

```bash
aws route53 list-resource-record-sets --hosted-zone-id <zone> \
  --query 'ResourceRecordSets[].[Name,Type,TTL,Failover,HealthCheckId]' --output table
aws route53 list-health-checks
aws cloudfront get-distribution-config --id <dist> --query 'DistributionConfig.OriginGroups'
aws acm list-certificates \
  --query 'CertificateSummaryList[].[DomainName,Type,Status,NotAfter,RenewalEligibility,InUse]' --output table
aws route53domains list-domains --region us-east-1 \
  --query 'Domains[].[DomainName,AutoRenew,Expiry]' --output table
```

- ACM certificates of type `IMPORTED` do not renew automatically. Check `NotAfter`.
- Certificates used by CloudFront live in `us-east-1`. List that region too.

**Origin and exposure** (Edge and Exposure in `../SKILL.md`):

```bash
# Security groups open to the internet, with the open ports (repeat with Ipv6Ranges[?CidrIpv6=='::/0'])
aws ec2 describe-security-groups \
  --query "SecurityGroups[?IpPermissions[?IpRanges[?CidrIp=='0.0.0.0/0']]].{id:GroupId,name:GroupName,ports:IpPermissions[?IpRanges[?CidrIp=='0.0.0.0/0']].[IpProtocol,FromPort,ToPort]}"
# Which load balancers are internet-facing, and their security groups
aws elbv2 describe-load-balancers --query 'LoadBalancers[].[LoadBalancerName,Type,Scheme,SecurityGroups]'
# CloudFront's origin-facing prefix list, to compare with the load balancer's inbound rules
aws ec2 describe-managed-prefix-lists --filters Name=prefix-list-name,Values=com.amazonaws.global.cloudfront.origin-facing \
  --query 'PrefixLists[].PrefixListId'
# Distributions: their web ACL, origins, and how many custom headers each origin sends (never the values)
aws cloudfront list-distributions --query 'DistributionList.Items[].[Id,WebACLId,join(`,`,Origins.Items[].DomainName)]' --output table
aws cloudfront get-distribution-config --id <dist> --query 'DistributionConfig.Origins.Items[].[Id,DomainName,CustomHeaders.Quantity]'
# Web ACLs (regional, and CloudFront's in us-east-1), their rules, and what each protects
aws wafv2 list-web-acls --scope REGIONAL --query 'WebACLs[].[Name,Id]' --output table
aws wafv2 list-web-acls --scope CLOUDFRONT --region us-east-1 --query 'WebACLs[].[Name,Id]' --output table
aws wafv2 get-web-acl --name <name> --scope <REGIONAL|CLOUDFRONT> --id <id> \
  --query 'WebACL.Rules[].[Priority,Name,Statement.ManagedRuleGroupStatement.Name,Statement.RateBasedStatement.Limit]' --output table
aws wafv2 list-resources-for-web-acl --web-acl-arn <arn>
# Data stores and admin surfaces with a public address
aws rds describe-db-instances --query 'DBInstances[?PubliclyAccessible].[DBInstanceIdentifier,Engine]' --output table
aws eks describe-cluster --name <cluster> --query 'cluster.resourcesVpcConfig.[endpointPublicAccess,publicAccessCidrs]'
aws s3control get-public-access-block --account-id <account>
aws s3api get-public-access-block --bucket <bucket>
```

- **An internet-facing load balancer behind CloudFront** whose security group allows `0.0.0.0/0` answers anyone who finds its DNS name. Restrict inbound to the origin-facing prefix list, and have a listener rule answer 403 to requests without the secret origin header (kept in Secrets Manager and rotated). Or move to a CloudFront VPC origin with an internal load balancer. The prefix list alone admits every CloudFront distribution, not only this one.
- **An origin with `CustomHeaders.Quantity` of 0** behind a public load balancer has nothing that proves a request came through this distribution.
- **A web ACL with no rules for the common attacks.** Look for the managed rule groups `AWSManagedRulesCommonRuleSet`, `AWSManagedRulesKnownBadInputsRuleSet`, and `AWSManagedRulesAmazonIpReputationList`, and a rate-based rule for the routes people abuse. A web ACL attached to no resource (`list-resources-for-web-acl` empty, and no distribution names it) protects nothing.
- **`PubliclyAccessible` on a database,** a public EKS endpoint whose `publicAccessCidrs` is `0.0.0.0/0`, or an account or bucket without all four public access block settings is a finding, even when a password or policy also guards it.

## Databases

**RDS instances.** Check `MultiAZ`, a standby in a second AZ, the retention period, deletion protection, and storage autoscaling (`MaxAllocatedStorage`). A retention period of `1` usually means the default was never chosen. A retention period of `0` disables automated backups and point-in-time recovery:

```bash
aws rds describe-db-instances \
  --query 'DBInstances[].[DBInstanceIdentifier,Engine,DBInstanceClass,MultiAZ,AvailabilityZone,SecondaryAvailabilityZone,BackupRetentionPeriod,DeletionProtection,MaxAllocatedStorage]' \
  --output table
```

**Aurora and Multi-AZ DB clusters.** Aurora storage is replicated across three AZs, but an Aurora cluster with only a writer has no instance to fail over to. A failure then means creating a new instance, which takes minutes. Check that at least one reader sits in a different AZ from the writer:

```bash
aws rds describe-db-clusters \
  --query 'DBClusters[].[DBClusterIdentifier,Engine,MultiAZ,BackupRetentionPeriod,DeletionProtection,ServerlessV2ScalingConfiguration.MinCapacity,ServerlessV2ScalingConfiguration.MaxCapacity]' \
  --output table
aws rds describe-db-clusters --db-cluster-identifier <cluster> \
  --query 'DBClusters[].DBClusterMembers[].[DBInstanceIdentifier,IsClusterWriter,PromotionTier]'
aws rds describe-db-instances --filters Name=db-cluster-id,Values=<cluster> \
  --query 'DBInstances[].[DBInstanceIdentifier,AvailabilityZone]'
```

**Connections, proxies, events, and cross-region backups:**

```bash
aws rds describe-db-proxies --query 'DBProxies[].[DBProxyName,EngineFamily,VpcSubnetIds]'
aws rds describe-event-subscriptions \
  --query 'EventSubscriptionsList[].[CustSubscriptionId,SourceType,EventCategoriesList]'
aws rds describe-db-instance-automated-backups --region <other-region>   # replicated automated backups
```

- The connection ceiling is `max_connections`. For PostgreSQL the default is a formula of instance memory, so read the real value with `SHOW max_connections` when you have read access. Compare it with every service at its autoscaling maximum times its pool size. Lambda and other bursty compute need RDS Proxy or another pooler. A `DatabaseConnections` alarm set for one class misfires after a class change.
- Failover, failure, and low-storage events should reach an alarm through an event subscription or EventBridge.

**RDS Proxy pool.** By default the proxy can keep up to half of its connections idle. Each idle backend holds memory on the database, so on a small instance this can push it into swap and trigger a restart. Cap `MaxIdleConnectionsPercent` there:

```bash
aws rds describe-db-proxy-target-groups --db-proxy-name <proxy> \
  --query 'TargetGroups[].ConnectionPoolConfig.[MaxConnectionsPercent,MaxIdleConnectionsPercent]'
```

**Read replicas.**
- RDS does not create a read replica when the primary's master password is managed by Secrets Manager (`ManageMasterUserPassword`), for every engine except SQL Server and Db2. Moving to a self-managed secret is a prerequisite of the replica.
- For RDS instances (not Aurora), a proxy fronts only the writer, never a read replica. The application needs its own pool and endpoint for replica reads, plus a fallback to the primary.

**Burstable classes.** A `db.t*` instance runs on CPU credits. Watch `CPUCreditBalance`. A database with sustained writes belongs on a non-burstable class.

**Storage.** For most engines, gp3 below 400 GiB has a baseline of 3,000 IOPS and 125 MiB/s, and 400 GiB or more raises it to 12,000 IOPS and 500 MiB/s. Read `ReadIOPS`, `WriteIOPS`, and `DiskQueueDepth` over two weeks before growing storage. Growth is one-way (storage never shrinks), and a storage change blocks further storage changes for at least six hours.

**DynamoDB.** Tables are replicated across AZs by the service. Check point-in-time recovery (off by default), deletion protection, the billing mode, global-table replicas when the target needs another region, and the autoscaling range for provisioned tables. For hot partitions, read the `ThrottledRequests`, `ReadThrottleEvents`, and `WriteThrottleEvents` metrics over the last two weeks:

```bash
aws dynamodb describe-table --table-name <table> \
  --query 'Table.[TableName,BillingModeSummary.BillingMode,DeletionProtectionEnabled,Replicas[].RegionName]'
aws dynamodb describe-continuous-backups --table-name <table> \
  --query 'ContinuousBackupsDescription.PointInTimeRecoveryDescription.PointInTimeRecoveryStatus'
aws application-autoscaling describe-scalable-targets --service-namespace dynamodb \
  --query 'ScalableTargets[].[ResourceId,ScalableDimension,MinCapacity,MaxCapacity]' --output table
```

**ElastiCache.** Replication groups need `AutomaticFailover` and `MultiAZ` enabled, with replicas in another AZ. A cache cluster outside any replication group is a single node. Check the eviction policy against how the cache is used: a cache that holds sessions or locks must not evict them silently.

```bash
aws elasticache describe-replication-groups \
  --query 'ReplicationGroups[].[ReplicationGroupId,AutomaticFailover,MultiAZ,length(MemberClusters),SnapshotRetentionLimit]' \
  --output table
aws elasticache describe-replication-groups --replication-group-id <rg> \
  --query 'ReplicationGroups[].NodeGroups[].NodeGroupMembers[].[CacheClusterId,PreferredAvailabilityZone,CurrentRole]'
aws elasticache describe-cache-clusters \
  --query 'CacheClusters[?ReplicationGroupId==null].[CacheClusterId,Engine,PreferredAvailabilityZone]'
aws elasticache describe-cache-parameters --cache-parameter-group-name <pg> \
  --query "Parameters[?ParameterName=='maxmemory-policy'].ParameterValue"
```

- ElastiCache publishes node metrics with the `CacheClusterId` dimension, so an alarm on the replication group never receives data. Alarm per node, and use `EngineCPUUtilization` for Redis/Valkey, which runs its engine on one core.
- Size nodes from measured `BytesUsedForCache`, `CurrConnections`, and `EngineCPUUtilization` at peak. A large node using a few percent of its memory is a cost finding.

A database or cache that runs on a standalone EC2 instance (see Compute) is a single point of failure and its own backup question.

## Storage and Messaging

**S3.** Standard storage spans AZs. A lifecycle rule that moves data with no other copy to `ONEZONE_IA` puts that data in a single AZ. `ReplicationConfigurationNotFoundError` means the bucket has no replication.

```bash
aws s3api get-bucket-versioning --bucket <bucket>
aws s3api get-bucket-replication --bucket <bucket>
aws s3api get-object-lock-configuration --bucket <bucket>
aws s3api get-bucket-lifecycle-configuration --bucket <bucket>
```

**EFS.** A file system with `AvailabilityZoneName` set is One Zone. Mount targets should exist in every AZ that has clients:

```bash
aws efs describe-file-systems --query 'FileSystems[].[FileSystemId,AvailabilityZoneName]'
aws efs describe-mount-targets --file-system-id <fs> --query 'MountTargets[].AvailabilityZoneName'
aws efs describe-backup-policy --file-system-id <fs>
```

**EBS.** Volumes are zonal. Check that snapshots come from Data Lifecycle Manager or AWS Backup: `aws dlm get-lifecycle-policies`.

**SQS.** Without a `RedrivePolicy`, a poison message is retried until the retention period expires. For a Lambda consumer, set `VisibilityTimeout` to at least six times the function timeout. Give the dead-letter queue a longer retention than the source queue.

```bash
aws sqs get-queue-attributes --queue-url <url> \
  --attribute-names RedrivePolicy VisibilityTimeout MessageRetentionPeriod
```

**EventBridge and SNS** targets need a dead-letter queue and a retry policy:

```bash
aws events list-targets-by-rule --rule <rule> --query 'Targets[].[Id,DeadLetterConfig.Arn,RetryPolicy]'
aws sns get-subscription-attributes --subscription-arn <sub> --query 'Attributes.RedrivePolicy'
```

## Backups and Restores

```bash
aws backup list-backup-plans
aws backup get-backup-plan --backup-plan-id <id> \
  --query 'BackupPlan.Rules[].[RuleName,ScheduleExpression,Lifecycle.DeleteAfterDays,CopyActions[].DestinationBackupVaultArn]'
aws backup list-protected-resources --query 'Results[].[ResourceType,ResourceArn,LastBackupTime]' --output table
aws backup list-backup-vaults --query 'BackupVaultList[].[BackupVaultName,Locked,NumberOfRecoveryPoints]' --output table
aws backup list-backup-jobs --by-state FAILED --by-created-after <date>
aws backup list-copy-jobs --by-created-after <date>
aws backup list-restore-jobs --by-status COMPLETED --query 'RestoreJobs[].[ResourceType,CompletionDate]'
aws backup list-restore-testing-plans
```

- Compare `list-protected-resources` with the data stores in the architecture table. A store that appears in neither AWS Backup nor its native backup setting is unprotected.
- Copy actions to another region or account, and a locked vault, are what survive an account compromise.
- An empty restore-job list, no restore testing plan, and no other drill record together mean the finding "restore untested".

## Alarms and Provider Events

```bash
aws cloudwatch describe-alarms --state-value INSUFFICIENT_DATA \
  --query 'MetricAlarms[].[AlarmName,StateUpdatedTimestamp]' --output table
aws events list-rules --query 'Rules[].[Name,State,EventPattern]'
```

- An alarm that has been in `INSUFFICIENT_DATA` for days watches a metric that never arrives: a wrong dimension, a per-node metric alarmed per group, or a metric that stopped when an optional feature such as Container Insights was turned off. It can never fire.
- An EventBridge rule on `"source": ["aws.health"]` sends AWS-side incidents to the alert topic. Filter `eventTypeCategory` to `issue` and `investigation`, so scheduled changes and account notifications stay on the AWS Health dashboard instead of the alert channel.

## Quotas

```bash
aws service-quotas list-service-quotas --service-code <lambda|ec2|rds|elasticloadbalancing|ses|...> \
  --query 'Quotas[].[QuotaName,Value,Adjustable]' --output table
```

- Compare each quota that bounds a scaling path with its usage at peak. Many quotas publish usage as CloudWatch metrics in the `AWS/Usage` namespace, which can carry an alarm.
- A quota increase can take days. Request it before a launch, not during one.

## Provider Assessments

Read these when they are already enabled; do not enable them as part of a review.

- **Resilience Hub:** `aws resiliencehub list-apps`, then `aws resiliencehub list-app-assessments --app-arn <app>`.
- **Trusted Advisor:** `aws trustedadvisor list-recommendations`, reading the fault-tolerance and service-limits results. Most checks need a Business support plan or higher.
- **Well-Architected Tool:** `aws wellarchitected list-workloads`.
- **AWS Config:** managed rules such as `rds-multi-az-support` report compliance with `aws configservice describe-compliance-by-config-rule`.

## Proving It

These calls change state, so they are not part of a review. Propose them with the finding they would prove, to run in a non-production environment after separate approval:

- **Database failover:** `aws rds reboot-db-instance --db-instance-identifier <db> --force-failover`, or `aws rds failover-db-cluster` for Aurora. Time the interruption the application sees.
- **Cache failover:** `aws elasticache test-failover --replication-group-id <rg> --node-group-id <id>`, then follow `aws elasticache describe-events --source-type replication-group --source-identifier <rg> --duration 30` until the failover completes. Watch the clients:
  - queue clients whose enqueue connection keeps a finite retry limit fail during the switch;
  - a connection still on the demoted node gets `READONLY` errors until it reconnects;
  - pub/sub subscribers must re-subscribe.
- **Temporary scale-up for a drill:** when non-production runs one node or one task to save cost, raise it in code for the drill and lower it after. Never change it by hand, or the next apply reverts it.
- **AZ loss:** the AWS Fault Injection Service AZ power-interruption scenario, run under load from `../../../testing/load-testing`.
- **Restore:** an AWS Backup restore testing plan, or a snapshot restored to a new instance and checked with read queries. Record the time against the RTO.

## IaC Settings to Grep

| Tool | Setting | Risk |
| --- | --- | --- |
| Terraform | `multi_az = false` or unset on `aws_db_instance` | Single-AZ database |
| Terraform | `skip_final_snapshot = true` | Destroying the resource loses the data |
| Terraform | `deletion_protection` unset or `false` | Accidental delete |
| Terraform | `backup_retention_period = 0` | No automated backups and no point-in-time recovery |
| Terraform | No `lifecycle { prevent_destroy = true }` on a stateful resource | A plan can destroy it |
| Terraform | `automatic_failover_enabled = false`, `num_cache_clusters = 1` | Single-node cache |
| Terraform | `point_in_time_recovery` unset on `aws_dynamodb_table` | PITR is off by default |
| Terraform | `min_size = 1`, `desired_count = 1` | One instance or task |
| Terraform | One `aws_nat_gateway` for subnets in several AZs | Cross-AZ egress dependency |
| Terraform | `availability_zone_name` on `aws_efs_file_system`, `ONEZONE_IA` transitions | Single-AZ storage |
| Terraform | `cidr_blocks = ["0.0.0.0/0"]` on an ingress rule for a port other than 80 or 443 | An admin or data port open to the internet |
| Terraform | `0.0.0.0/0` ingress on the security group of a load balancer that CloudFront fronts | Origin answers around the edge |
| Terraform | `publicly_accessible = true` on `aws_db_instance`; `endpoint_public_access = true` with no `public_access_cidrs` on `aws_eks_cluster` | Data store or cluster API on the internet |
| Terraform | A bucket with no `aws_s3_bucket_public_access_block`, or one with any setting `false` | Bucket can be made public |
| Terraform | An `aws_wafv2_web_acl` with no managed rule group and no `rate_based_statement` | WAF in name only |
| CDK | `publiclyAccessible: true` on a database; `Peer.anyIpv4()` on a port other than 80 or 443 | Data store or admin port on the internet |
| CDK | `removalPolicy: RemovalPolicy.DESTROY`, `autoDeleteObjects: true` | Data deleted with the stack |
| CDK | `maxAzs: 1`, `natGateways: 1` | Single-AZ VPC or egress |
| CDK | `multiAz` unset on `rds.DatabaseInstance` | Defaults to single AZ |
| CDK | Point-in-time recovery unset on a DynamoDB table | Off by default |
| CDK | A changed construct ID on a stateful construct | New logical ID, so the resource is replaced |
| CloudFormation | No `DeletionPolicy` / `UpdateReplacePolicy` of `Retain` or `Snapshot` on a stateful resource | Data deleted on stack delete or replacement |
| CloudFormation | `MultiAZ: false`, `BackupRetentionPeriod: 0`, no `PointInTimeRecoverySpecification` | Same as the Terraform rows |

Read the plan as well as the code: `terraform plan` shows `-/+` and "forces replacement", and `cdk diff` shows "requires replacement". Creating a CloudFormation change set is an API write, so ask before creating one.
