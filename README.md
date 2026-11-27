# Highly Available Web Application on AWS (Unicorn Travel Agency)

A fault-tolerant, auto-scaling web application infrastructure deployed on Amazon Web Services (AWS) in `us-east-1`. This project eliminates single points of failure across network, load balancing, compute, and persistence layers by distributing EC2 instances across multiple Availability Zones behind an Application Load Balancer (ALB) with automated health checks and self-healing recovery.

---

## Reference Architecture Overview

![End-to-End AWS High Availability Architecture](./images/architecture_diagram.jpg)

### Architectural Tiers & Traffic Flow
1. **Edge & DNS Layer:** Users resolve the domain via **Amazon Route 53** and connect through **Amazon CloudFront** (which caches static assets stored in **Amazon S3**) before forwarding dynamic HTTP requests to the load balancer.
2. **Load Balancing Layer:** An internet-facing **Application Load Balancer (`TravelAgencyServers-ALB`)** deployed across three public subnets (`us-east-1a`, `us-east-1b`, `us-east-1c`) distributes incoming traffic on port `80` across healthy backend targets.
3. **Compute & Auto Scaling Layer:** An **EC2 Auto Scaling Group (`TravelAgencyWebServers`)** launches `t3.micro` instances from a unified launch template (`TravelAgencyTemplate`) across multiple Availability Zones, automatically replacing unhealthy nodes and scaling capacity based on demand.
4. **Monitoring & Data Persistence Layer:** **Amazon CloudWatch** tracks instance metrics (such as CPU utilization) to trigger scaling policies, while backend instances connect to a Multi-AZ **Amazon RDS** deployment (primary DB instance with a synchronous standby replica for automatic failover).

---

## AWS Resource & Network Inventory

| Resource Type | Name / Identifier | Configuration Details |
| :--- | :--- | :--- |
| **VPC** | `TravelAgencyVpc` (`10.0.0.0/16`) | Custom VPC spanning `us-east-1a`, `us-east-1b`, and `us-east-1c` |
| **Public Subnets** | `PublicSubnet1` (`10.0.0.0/19`), `PublicSubnet2` (`10.0.32.0/19`), `PublicSubnet3` (`10.0.64.0/19`) | Internet-routable subnets across `us-east-1a`, `us-east-1b`, and `us-east-1c` |
| **Private Subnet** | `PrivateSubnet1` (`10.0.96.0/19`) | Isolated subnet in `us-east-1a` |
| **Target Group** | `TravelAgencyWebServer-TG` | Target type: `Instance` \| Protocol: `HTTP:80` \| Health check path: `/health` |
| **Application Load Balancer** | `TravelAgencyServers-ALB` | Scheme: `Internet-facing` \| IP type: `IPv4` \| Multi-AZ (`us-east-1a`, `1b`, `1c`) |
| **ALB Security Group** | `TravelAgencyLoadBalancer` | Inbound: `HTTP (80)` from `0.0.0.0/0` \| Outbound: `HTTP (80)` to Web Server SG |
| **Web Server Security Group** | EC2 Instance SG | Inbound: `HTTP (80)` restricted strictly to `TravelAgencyLoadBalancer` SG |
| **Auto Scaling Group** | `TravelAgencyWebServers` | Launch Template: `TravelAgencyTemplate` (`t3.micro`) \| Capacity: Min `1`, Desired `2`, Max `2` |

---

## Step-by-Step Implementation Walkthrough

### 1. AWS Environment Baseline & Initial Single-AZ Footprint
* **AWS Management Console Home:** Entry point to EC2, VPC, and CloudWatch services in `us-east-1`.

![AWS Management Console Home](./images/capture_01.png)

* **Initial Auto Scaling Group (`TravelAgencyWebServers`):** Starts at desired capacity of `1` instance launched from `TravelAgencyTemplate`.

![Initial Auto Scaling Group](./images/capture_02.png)

* **Single Running Instance (`us-east-1a`):** The Auto Scaling Group initially runs a single `t3.micro` instance (`i-0965f60103c68c53a`) in `use1-az1`.

![Auto Scaling Instance View](./images/capture_03.png)

* **EC2 Instance Summary:** Details for `i-0965f60103c68c53a` inside `TravelAgencyVpc` (`10.0.2.93`). Operating a single instance in one Availability Zone creates a single point of failure.

![EC2 Instance Summary](./images/capture_04.png)

---

### 2. Target Group Creation (`TravelAgencyWebServer-TG`)
* **Target Type Selection:** Selected **Instances** so the ALB can route HTTP traffic directly to EC2 instances managed by the Auto Scaling Group.

![Create Target Group](./images/capture_05.png)

* **Target Group Overview:** Created `TravelAgencyWebServer-TG` listening on `HTTP:80` inside `TravelAgencyVpc`, ready to register targets from the Auto Scaling Group.

![Target Group Details](./images/capture_06.png)

---

### 3. Provisioning the Multi-AZ Application Load Balancer (`TravelAgencyServers-ALB`)
* **Load Balancers Console:** Verified no load balancers existed prior to provisioning.

![Load Balancers Console](./images/capture_07.png)

* **Load Balancer Type Selection:** Selected **Application Load Balancer (ALB)** for Layer 7 HTTP/HTTPS request routing.

![Select Application Load Balancer](./images/capture_08.png)

* **Basic ALB Configuration:** Named the load balancer `TravelAgencyServers-ALB` with an **Internet-facing** scheme to accept public web traffic.

![ALB Basic Configuration](./images/capture_09.png)

* **Availability Zone Mapping (`us-east-1a`):** Mapped `TravelAgencyVpc` and selected `PublicSubnet1` (`10.0.0.0/19`) in `us-east-1a`.

![ALB Subnet Mapping AZ1](./images/capture_10.png)

* **Multi-AZ Subnet Expansion (`us-east-1a`, `us-east-1b`, `us-east-1c`):** Enabled `PublicSubnet1` (`10.0.0.0/19`), `PublicSubnet2` (`10.0.32.0/19`), and `PublicSubnet3` (`10.0.64.0/19`) to ensure cross-AZ high availability.

![ALB Multi-AZ Subnets](./images/capture_11.png)

* **Listener & Routing Action:** Configured the HTTP:80 listener default action to forward `100%` of incoming traffic to `TravelAgencyWebServer-TG`.

![ALB Listener Default Action](./images/capture_12.png)

* **ALB Provisioning Status:** Provisioned `TravelAgencyServers-ALB` across all three Availability Zones.

![ALB Provisioning Status](./images/capture_13.png)

---

### 4. Integrating the Auto Scaling Group with the Target Group
* **ASG Load Balancing Integration:** Edited `TravelAgencyWebServers` under the **Integrations** tab to attach `TravelAgencyWebServer-TG`, enabling automatic target registration and ELB health checks.

![ASG Target Group Integration](./images/capture_14.png)

---

### 5. Security Hardening via Security Group Chaining
* **Create ALB Security Group (`TravelAgencyLoadBalancer`):** Created a dedicated security group inside `TravelAgencyVpc` for the load balancer.

![Create ALB Security Group](./images/capture_15.png)

* **ALB Inbound & Outbound Rules:** Allowed public inbound `HTTP (80)` from `0.0.0.0/0`, and restricted outbound `HTTP (80)` strictly to the backend web server security group (`sg-0032104e18f508c3c`).

![ALB Security Group Rules](./images/capture_16.png)

* **ALB Security Group Created:** Verified `sg-09a0b07ba038330ab` (`TravelAgencyLoadBalancer`) with 1 inbound and 1 outbound rule.

![ALB Security Group Summary](./images/capture_17.png)

* **Web Server Security Group Chaining:** Updated the backend EC2 instance security group (`sg-06fe6cbe2edcc9470`) inbound rules to allow `HTTP (80)` **only** from the ALB security group, blocking direct internet access to instances.

![Web Server Security Group Inbound Rule](./images/capture_18.png)

* **ALB Active State & DNS Endpoint:** Verified `TravelAgencyServers-ALB` transitioned to **Active** with DNS endpoint `TravelAgencyServers-ALB-1719185819.us-east-1.elb.amazonaws.com`.

![ALB Active State](./images/capture_19.png)

* **Attach Hardened Security Group to ALB:** Replaced the default security group on `TravelAgencyServers-ALB` with `TravelAgencyLoadBalancer`.

![Attach Security Group to ALB](./images/capture_20.png)

---

### 6. Live Application & Health Check Verification
* **Frontend Application Check:** Accessed the ALB endpoint in a browser to confirm the **Unicorn Travel Agency** application loaded properly.

![Unicorn Travel Agency Frontend](./images/capture_21.png)

* **Custom `/health` Endpoint Check:** Queried `/health` and confirmed HTTP `200` response returning `Instance i-00325bd2bdf1cf66f is healthy`.

![Health Check Endpoint Output](./images/capture_22.png)

* **Target Group Health Check Path Configuration:** Configured `TravelAgencyWebServer-TG` to probe `/health` over HTTP.

![Target Group Health Check Path](./images/capture_23.png)

* **Health Check Threshold & Interval Tuning:** Set Healthy/Unhealthy thresholds to `2`, Timeout to `5s`, and Interval to `5s` for rapid failure detection.

![Health Check Advanced Settings](./images/capture_24.png)

---

### 7. Fault-Tolerance & Self-Healing Validation
* **Initial ASG Network Configuration:** Reviewed `TravelAgencyWebServers` subnet configuration prior to failure simulation.

![ASG Network Configuration](./images/capture_25.png)

* **Simulated Node Failure:** Manually terminated active EC2 instance `i-01aeff4fa1ae03b0e` to test automated recovery; the Auto Scaling Group immediately launched replacement instance `i-0f7593186a60ffdaf`.

![EC2 Instance Termination and Replacement](./images/capture_26.png)

* **Auto Scaling Activity Verification:** Confirmed in the **Activity** log that AWS detected the terminated/unhealthy node (`i-01aeff4fa1ae03b0e`) and automatically launched `i-0f7593186a60ffdaf` to maintain desired capacity.

![ASG Self-Healing Activity Log](./images/capture_27.png)

---

### 8. Multi-AZ Expansion & Horizontal Scaling
* **Multi-AZ Subnet Placement:** Updated `TravelAgencyWebServers` network settings to distribute instances across both `us-east-1a` (`PublicSubnet1`) and `us-east-1b` (`PublicSubnet2`) with **Balanced best effort** distribution.

![ASG Multi-AZ Subnet Selection](./images/capture_28.png)

* **Group Size & Capacity Scaling:** Updated Auto Scaling Group capacity limits to **Min: 1**, **Desired: 2**, and **Max: 2**.

![ASG Group Size Update](./images/capture_29.png)

* **Capacity Update Confirmation:** Verified `TravelAgencyWebServers` updated capacity settings successfully.

![ASG Capacity Updated](./images/capture_30.png)

* **Scale-Out Activity Verification:** Confirmed in the **Activity** log that Auto Scaling launched a second EC2 instance (`i-046383da013d82f27`) to scale capacity from `1` to `2` across Availability Zones.

![ASG Scale-Out Activity Log](./images/capture_31.png)

---

## Repository Structure

```text
.
├── README.md
└── images/
    ├── architecture_diagram.png
    ├── capture_01.png
    ├── ...
    └── capture_31.png
```
