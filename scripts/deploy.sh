cat <<'DEPLOY_EOF' > deploy.sh
#!/bin/bash
set -euo pipefail

export AWS_REGION="us-east-1"
PROJECT="TravelAgency"

echo "=== 1. Writing scripts/user-data.sh ==="
mkdir -p scripts
cat <<'USERDATA_EOF' > scripts/user-data.sh
#!/bin/bash
set -euo pipefail
dnf update -y || yum update -y
dnf install -y httpd || yum install -y httpd
systemctl enable httpd
systemctl start httpd

TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
INSTANCE_ID=$(curl -sH "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/instance-id")
AZ=$(curl -sH "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/placement/availability-zone")

echo "Instance ${INSTANCE_ID} is healthy" > /var/www/html/health

cat <<EOF > /var/www/html/index.html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <title>Unicorn Travel Agency</title>
  <style>
    body { margin:0; min-height:100vh; background:linear-gradient(135deg,#1e1b2e,#3a2342,#191624);
           color:#f3f4f6; font-family:'Segoe UI',sans-serif; display:flex; flex-direction:column; justify-content:space-between; }
    nav { display:flex; justify-content:space-between; padding:24px 48px; }
    main { text-align:center; }
    h1 { font-size:4.5rem; letter-spacing:0.35em; font-weight:300; color:#b93838; }
    p { color:#9ca3af; margin-top:20px; }
  </style>
</head>
<body>
  <nav><span>Sign In</span><span>About &nbsp;&nbsp; Help</span></nav>
  <main>
    <h1>UNICORN<br/>TRAVEL AGENCY</h1>
    <p>Served by <strong>${INSTANCE_ID}</strong> (${AZ})</p>
  </main>
  <div style="padding:16px"></div>
</body>
</html>
EOF
systemctl restart httpd
USERDATA_EOF

USER_DATA_B64=$(base64 -w 0 scripts/user-data.sh)

echo "=== 2. Creating VPC, Internet Gateway, and Multi-AZ Subnets ==="
VPC_ID=$(aws ec2 create-vpc --cidr-block 10.0.0.0/16 --region "$AWS_REGION" \
  --tag-specifications "ResourceType=vpc,Tags=[{Key=Name,Value=${PROJECT}Vpc}]" \
  --query 'Vpc.VpcId' --output text)
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-support '{"Value":true}' --region "$AWS_REGION"
aws ec2 modify-vpc-attribute --vpc-id "$VPC_ID" --enable-dns-hostnames '{"Value":true}' --region "$AWS_REGION"

IGW_ID=$(aws ec2 create-internet-gateway --region "$AWS_REGION" \
  --tag-specifications "ResourceType=internet-gateway,Tags=[{Key=Name,Value=${PROJECT}-IGW}]" \
  --query 'InternetGateway.InternetGatewayId' --output text)
aws ec2 attach-internet-gateway --vpc-id "$VPC_ID" --internet-gateway-id "$IGW_ID" --region "$AWS_REGION"

SUBNET_1=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.0.0/19 --availability-zone us-east-1a \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=PublicSubnet1}]" --query 'Subnet.SubnetId' --output text)
SUBNET_2=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.32.0/19 --availability-zone us-east-1b \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=PublicSubnet2}]" --query 'Subnet.SubnetId' --output text)
SUBNET_3=$(aws ec2 create-subnet --vpc-id "$VPC_ID" --cidr-block 10.0.64.0/19 --availability-zone us-east-1c \
  --tag-specifications "ResourceType=subnet,Tags=[{Key=Name,Value=PublicSubnet3}]" --query 'Subnet.SubnetId' --output text)

for S in "$SUBNET_1" "$SUBNET_2" "$SUBNET_3"; do
  aws ec2 modify-subnet-attribute --subnet-id "$S" --map-public-ip-on-launch --region "$AWS_REGION"
done

RTB_ID=$(aws ec2 create-route-table --vpc-id "$VPC_ID" --region "$AWS_REGION" \
  --tag-specifications "ResourceType=route-table,Tags=[{Key=Name,Value=${PROJECT}-PublicRT}]" \
  --query 'RouteTable.RouteTableId' --output text)
aws ec2 create-route --route-table-id "$RTB_ID" --destination-cidr-block 0.0.0.0/0 --gateway-id "$IGW_ID" --region "$AWS_REGION" >/dev/null
for S in "$SUBNET_1" "$SUBNET_2" "$SUBNET_3"; do
  aws ec2 associate-route-table --route-table-id "$RTB_ID" --subnet-id "$S" --region "$AWS_REGION" >/dev/null
done

echo "=== 3. Configuring Security Group Chaining ==="
ALB_SG_ID=$(aws ec2 create-security-group --group-name "${PROJECT}LoadBalancer" \
  --description "Allow Access to the travel agency load balancer from the internet" \
  --vpc-id "$VPC_ID" --region "$AWS_REGION" --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress --group-id "$ALB_SG_ID" --protocol tcp --port 80 --cidr 0.0.0.0/0 --region "$AWS_REGION" >/dev/null

WEB_SG_ID=$(aws ec2 create-security-group --group-name "${PROJECT}WebServerSG" \
  --description "Allow HTTP traffic exclusively from ALB" \
  --vpc-id "$VPC_ID" --region "$AWS_REGION" --query 'GroupId' --output text)
aws ec2 authorize-security-group-ingress --group-id "$WEB_SG_ID" --protocol tcp --port 80 --source-group "$ALB_SG_ID" --region "$AWS_REGION" >/dev/null

echo "=== 4. Creating Launch Template (Latest Amazon Linux 2023 AMI) ==="
AMI_ID=$(aws ssm get-parameter --name /aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64 \
  --region "$AWS_REGION" --query 'Parameter.Value' --output text)

LT_ID=$(aws ec2 create-launch-template \
  --launch-template-name "${PROJECT}Template" \
  --version-description "v1" \
  --launch-template-data "{\"ImageId\":\"${AMI_ID}\",\"InstanceType\":\"t3.micro\",\"SecurityGroupIds\":[\"${WEB_SG_ID}\"],\"UserData\":\"${USER_DATA_B64}\"}" \
  --region "$AWS_REGION" --query 'LaunchTemplate.LaunchTemplateId' --output text)

echo "=== 5. Creating Target Group & Application Load Balancer ==="
TG_ARN=$(aws elbv2 create-target-group --name "${PROJECT}WebServer-TG" --protocol HTTP --port 80 \
  --vpc-id "$VPC_ID" --target-type instance \
  --health-check-protocol HTTP --health-check-path "/health" \
  --health-check-interval-seconds 5 --health-check-timeout-seconds 5 \
  --healthy-threshold-count 2 --unhealthy-threshold-count 2 \
  --region "$AWS_REGION" --query 'TargetGroups[0].TargetGroupArn' --output text)

ALB_ARN=$(aws elbv2 create-load-balancer --name "${PROJECT}Servers-ALB" \
  --subnets "$SUBNET_1" "$SUBNET_2" "$SUBNET_3" --security-groups "$ALB_SG_ID" \
  --scheme internet-facing --type application --ip-address-type ipv4 \
  --region "$AWS_REGION" --query 'LoadBalancers[0].LoadBalancerArn' --output text)

aws elbv2 create-listener --load-balancer-arn "$ALB_ARN" --protocol HTTP --port 80 \
  --default-actions Type=forward,TargetGroupArn="$TG_ARN" --region "$AWS_REGION" >/dev/null

echo "=== 6. Creating Multi-AZ Auto Scaling Group ==="
aws autoscaling create-auto-scaling-group \
  --auto-scaling-group-name "${PROJECT}WebServers" \
  --launch-template "LaunchTemplateId=${LT_ID},Version=\$Latest" \
  --min-size 1 --desired-capacity 2 --max-size 2 \
  --vpc-zone-identifier "${SUBNET_1},${SUBNET_2},${SUBNET_3}" \
  --target-group-arns "$TG_ARN" \
  --health-check-type ELB --health-check-grace-period 60 \
  --tags "Key=Name,Value=${PROJECT}WebServers,PropagateAtLaunch=true" \
  --region "$AWS_REGION"

ALB_DNS=$(aws elbv2 describe-load-balancers --load-balancer-arns "$ALB_ARN" \
  --region "$AWS_REGION" --query 'LoadBalancers[0].DNSName' --output text)

echo "=========================================="
echo "Deployment Complete!"
echo "Application URL: http://${ALB_DNS}"
echo "Health Check URL: http://${ALB_DNS}/health"
echo "=========================================="
DEPLOY_EOF
chmod +x deploy.sh && ./deploy.sh
