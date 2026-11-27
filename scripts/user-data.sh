#!/bin/bash
set -euo pipefail

# 1. Update packages and install Apache web server (supports Amazon Linux 2 / 2023)
dnf update -y || yum update -y
dnf install -y httpd || yum install -y httpd

systemctl enable httpd
systemctl start httpd

# 2. Retrieve Instance Metadata securely via IMDSv2
TOKEN=$(curl -sX PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 21600")
INSTANCE_ID=$(curl -sH "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/instance-id")
AZ=$(curl -sH "X-aws-ec2-metadata-token: $TOKEN" \
  "http://169.254.169.254/latest/meta-data/placement/availability-zone")

# 3. Create the /health endpoint probed by TravelAgencyWebServer-TG
echo "Instance ${INSTANCE_ID} is healthy" > /var/www/html/health

# 4. Deploy the Unicorn Travel Agency landing page
cat <<EOF > /var/www/html/index.html
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="UTF-8" />
  <meta name="viewport" content="width=device-width, initial-scale=1.0" />
  <title>Unicorn Travel Agency</title>
  <style>
    * { box-sizing: border-box; margin: 0; padding: 0; font-family: 'Segoe UI', sans-serif; }
    body {
      min-height: 100vh;
      background: linear-gradient(135deg, #1e1b2e 0%, #3a2342 50%, #191624 100%);
      color: #f3f4f6;
      display: flex;
      flex-direction: column;
      justify-content: space-between;
    }
    nav {
      display: flex;
      justify-content: space-between;
      padding: 24px 48px;
      font-size: 1.1rem;
      color: #d1d5db;
    }
    nav a { color: #d1d5db; text-decoration: none; margin-left: 24px; }
    main {
      text-align: center;
      padding: 40px 20px;
    }
    h1 {
      font-size: clamp(2.5rem, 6vw, 5rem);
      letter-spacing: 0.35em;
      font-weight: 300;
      color: #b93838;
      line-height: 1.3;
    }
    .meta {
      margin-top: 28px;
      font-size: 0.95rem;
      color: #9ca3af;
      letter-spacing: 0.08em;
    }
    footer {
      text-align: center;
      padding: 16px;
      font-size: 0.85rem;
      color: #6b7280;
    }
  </style>
</head>
<body>
  <nav>
    <div><strong>Sign In</strong></div>
    <div><a href="#">About</a><a href="#">Help</a></div>
  </nav>
  <main>
    <h1>UNICORN<br/>TRAVEL AGENCY</h1>
    <p class="meta">Served by Instance <strong>${INSTANCE_ID}</strong> in <strong>${AZ}</strong></p>
  </main>
  <footer>Highly Available Multi-AZ Architecture on AWS</footer>
</body>
</html>
EOF

chown -R apache:apache /var/www/html
chmod -R 755 /var/www/html
systemctl restart httpd
