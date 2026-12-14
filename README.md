# MuchTodo Backend Deployment (StartupTech)

This repository provisions AWS infrastructure for the **MuchTodo** Golang backend with Terraform,
containerizes the backend with Docker, and runs it against MongoDB with Docker Compose on an EC2
instance behind an Application Load Balancer.

Application source: [Innocent9712/much-to-do (feature/backend-only)](https://github.com/Innocent9712/much-to-do/tree/feature/backend-only),
vendored in `much-to-do/`.

## Architecture

```
                         Internet
                            |
                 +----------+-----------+
                 |  ALB (port 80)       |  public subnets (AZ a, AZ b)
                 +----------+-----------+
                            | :8080 (health check: /health)
   You --SSH:22--> Bastion (EIP, public subnet 1)
                            | SSH:22
                 +----------v-----------+            +-------------------+
                 | Backend EC2          |  :27017    | MongoDB EC2       |
                 | Docker Compose:      | ---------> | mongod (systemd)  |
                 |  backend + mongodb   |            |                   |
                 +----------------------+            +-------------------+
                  private subnet 1                    private subnet 2
                            |
                 NAT Gateway (public subnet 1) -> Internet Gateway (outbound only)
```

| Component | Details |
|---|---|
| VPC | `startuptech-vpc`, `10.0.0.0/16`, DNS hostnames + DNS support enabled |
| Public subnets | `10.0.1.0/24` (AZ 1), `10.0.2.0/24` (AZ 2), route to Internet Gateway |
| Private subnets | `10.0.3.0/24` (AZ 1), `10.0.4.0/24` (AZ 2), route to NAT Gateway |
| Bastion | `t3.micro`, Amazon Linux 2, public subnet 1, Elastic IP |
| Backend | `t3.micro`, Amazon Linux 2, private subnet 1, user data installs Docker + Docker Compose |
| MongoDB | `t3.micro`, Amazon Linux 2, private subnet 2, user data installs MongoDB 7.0 |
| ALB | Public subnets, listener :80 forwards to target group :8080, health check `/health` |

### Security groups (least privilege)

| Security group | Inbound rule | Source |
|---|---|---|
| `startuptech-alb-sg` | TCP 80, TCP 443 | `0.0.0.0/0` |
| `startuptech-bastion-sg` | TCP 22 | your IP only (`var.my_ip`) |
| `startuptech-backend-sg` | TCP 8080 | ALB security group only |
| `startuptech-backend-sg` | TCP 22 | Bastion security group only |
| `startuptech-mongodb-sg` | TCP 27017 | Backend security group only |

## Repository structure

```
backend-deployment-assessment/
├── terraform/
│   ├── main.tf                     # all AWS resources
│   ├── variables.tf                # region, instance types, your IP
│   ├── outputs.tf                  # VPC ID, ALB DNS, bastion IP, backend private IP
│   ├── terraform.tfvars.example    # copy to terraform.tfvars
│   ├── terraform.tfstate           # exported state (no secrets)
│   └── user_data/
│       ├── backend_setup.sh        # installs Docker + Docker Compose
│       └── mongodb_setup.sh        # installs and starts MongoDB
├── much-to-do/                     # Go backend source
├── Dockerfile                      # multi-stage build, non-root, HEALTHCHECK
├── docker-compose.yml              # backend + MongoDB
├── .dockerignore
├── .env.example                    # copy to .env (JWT secret)
├── evidence/                       # screenshots
└── README.md
```

## Prerequisites

- An AWS account and an IAM user with permissions for VPC, EC2, ELB and EIP
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html), configured with `aws configure`
- [Terraform](https://developer.hashicorp.com/terraform/install) >= 1.5 (AWS provider `~> 6.0`)
- [Docker Desktop](https://docs.docker.com/get-docker/) (Docker Engine + Docker Compose v2) for local testing
- Git and an OpenSSH client (built in on Windows 10/11, macOS and Linux)
- An SSH key pair at `~/.ssh/startuptech-key` / `~/.ssh/startuptech-key.pub`

Create the SSH key if you don't have one:

```bash
ssh-keygen -t ed25519 -f ~/.ssh/startuptech-key -N ""
```

Check your AWS credentials:

```bash
aws sts get-caller-identity
```

## Phase 1: Provision the infrastructure with Terraform

### 1. Clone the repository

```bash
git clone https://github.com/sirkels35/backend-deployment-assessment.git
cd backend-deployment-assessment/terraform
```

### 2. Set your variables

```bash
cp terraform.tfvars.example terraform.tfvars
```

Find your public IP and put it in `terraform.tfvars` as `my_ip` with a `/32` suffix:

```bash
curl -s https://checkip.amazonaws.com
```

```hcl
aws_region            = "eu-north-1"
bastion_instance_type = "t3.micro"
backend_instance_type = "t3.micro"
mongodb_instance_type = "t3.micro"
my_ip                 = "203.0.113.10/32"   # your IP here
```

`terraform.tfvars` is in `.gitignore` and is never committed.

### 3. Initialize, plan and apply

```bash
terraform init
terraform fmt -check
terraform validate
terraform plan
terraform apply        # type "yes" when prompted
```

### 4. Read the outputs

```bash
terraform output
```

| Output | Used for |
|---|---|
| `vpc_id` | ID of `startuptech-vpc` |
| `alb_dns_name` | Public URL of the backend |
| `bastion_public_ip` | SSH jump host |
| `backend_private_ip` | SSH target behind the bastion |

The user data scripts take 2-4 minutes to finish after the instances start. Their logs are in
`/var/log/user-data.log` on each instance.

> If your public IP changes, update `my_ip` in `terraform.tfvars` and run `terraform apply` again.
> Don't edit the security group in the AWS Console.

## Phase 2: Build and run with Docker locally

Run these from the repository root.

### 1. Set the JWT secret

```bash
cp .env.example .env
# edit .env and set JWT_SECRET_KEY, e.g. the output of: openssl rand -hex 32
```

### 2. Build the image

```bash
docker build -t muchtodo-backend:latest .
docker images muchtodo-backend
```

The Dockerfile:

- **Builder stage:** `golang:1.25.1-alpine` downloads the modules and compiles a static binary (`CGO_ENABLED=0`).
- **Runtime stage:** `alpine:3.22` with only the compiled binary and CA certificates.
- **Non-root:** the app runs as the unprivileged user `app`.
- **Port:** exposes `8080`.
- **Health:** a `HEALTHCHECK` calls `http://127.0.0.1:8080/health`.

### 3. Start the stack

```bash
docker compose up -d --build
docker compose ps
```

Both `muchtodo-mongodb` and `muchtodo-backend` should show `Up (healthy)`. The backend waits until
MongoDB passes its health check (`depends_on: condition: service_healthy`).

### 4. Test the API

```bash
curl -i http://localhost:8080/health
# HTTP/1.1 200 OK
# {"cache":"disabled","database":"ok"}
```

### 5. Stop locally

```bash
docker compose down        # keep the MongoDB volume
docker compose down -v     # also delete the MongoDB data volume
```

### Compose summary

| Setting | Value |
|---|---|
| Services | `backend` (built from `Dockerfile`), `mongodb` (`mongo:7.0`) |
| Network | `muchtodo-network` (bridge), shared by both services |
| Volume | `mongodb_data` mounted at `/data/db` (persistent) |
| Backend env | `PORT`, `MONGO_URI=mongodb://mongodb:27017`, `DB_NAME`, `JWT_SECRET_KEY`, `JWT_EXPIRATION_HOURS`, `ENABLE_CACHE`, `LOG_LEVEL`, `LOG_FORMAT` |
| Startup order | backend waits for MongoDB to be healthy |
| Restart policy | `unless-stopped` on both services |

## Phase 3: Deploy to the backend EC2 instance

### 1. Load your key into the SSH agent

Agent forwarding (`-A`) lets the bastion use your key to reach the backend, so the private key
never leaves your machine.

macOS / Linux / Git Bash:

```bash
eval "$(ssh-agent -s)"
ssh-add ~/.ssh/startuptech-key
```

Windows PowerShell (run as Administrator once to enable the agent):

```powershell
Get-Service ssh-agent | Set-Service -StartupType Automatic
Start-Service ssh-agent
ssh-add $HOME\.ssh\startuptech-key
```

### 2. SSH to the backend through the bastion

```bash
cd terraform
BASTION_IP=$(terraform output -raw bastion_public_ip)
BACKEND_IP=$(terraform output -raw backend_private_ip)

ssh -A -J ec2-user@$BASTION_IP ec2-user@$BACKEND_IP
```

PowerShell:

```powershell
$BASTION_IP = terraform output -raw bastion_public_ip
$BACKEND_IP = terraform output -raw backend_private_ip
ssh -A -J "ec2-user@$BASTION_IP" "ec2-user@$BACKEND_IP"
```

### 3. Check the user data result on the backend server

```bash
sudo tail -n 20 /var/log/user-data.log
docker --version
docker compose version
```

### 4. Clone the repository and start the application

```bash
git clone https://github.com/sirkels35/backend-deployment-assessment.git
cd backend-deployment-assessment

cp .env.example .env
sed -i "s/^JWT_SECRET_KEY=.*/JWT_SECRET_KEY=$(openssl rand -hex 32)/" .env

sudo docker compose up -d --build
sudo docker compose ps
curl -i http://localhost:8080/health
```

#### Option B: deploy a prebuilt image (used for this submission)

A `t3.micro` has 1 GiB of RAM. Compiling the Go binary on it (`go mod download` + `go build`) can
run out of memory or take a very long time. For this deployment, the image was built locally and
copied to the server through the bastion. The repository is still cloned on the server for
`docker-compose.yml` and `.env.example`.

On your machine (repository root):

```bash
docker build -t muchtodo-backend:latest .
docker save muchtodo-backend:latest -o muchtodo-backend.tar     # *.tar is gitignored

BASTION_IP=$(terraform -chdir=terraform output -raw bastion_public_ip)
BACKEND_IP=$(terraform -chdir=terraform output -raw backend_private_ip)
scp -J ec2-user@$BASTION_IP muchtodo-backend.tar ec2-user@$BACKEND_IP:~
```

On the backend server:

```bash
git clone https://github.com/sirkels35/backend-deployment-assessment.git
cd backend-deployment-assessment
cp .env.example .env
sed -i "s/^JWT_SECRET_KEY=.*/JWT_SECRET_KEY=$(openssl rand -hex 32)/" .env

sudo docker load -i ~/muchtodo-backend.tar
sudo docker compose up -d          # no --build: uses the loaded muchtodo-backend:latest image
sudo docker compose ps
curl -i http://localhost:8080/health
```

The `backend` service in `docker-compose.yml` sets both `build:` and `image: muchtodo-backend:latest`.
Compose uses the loaded image if it's there and builds from the `Dockerfile` if it isn't, so the
same file works for both options.

### 5. Check it through the ALB

From your own machine:

```bash
ALB_DNS=$(terraform -chdir=terraform output -raw alb_dns_name)
curl -i http://$ALB_DNS/health
```

It should return `HTTP/1.1 200 OK` with `{"cache":"disabled","database":"ok"}`. In the AWS Console,
**EC2 → Target Groups → startuptech-backend-tg** should show the backend target as **healthy**.

## Troubleshooting

| Symptom | Fix |
|---|---|
| `ssh: connect to host ... Connection timed out` | Your public IP changed. Update `my_ip` in `terraform.tfvars`, then run `terraform apply`. |
| `Permission denied (publickey)` on the backend hop | Run `ssh-add` before connecting and use `-A`. |
| `docker: command not found` on the backend | User data is still running. Check `sudo tail -f /var/log/user-data.log`. |
| Target group shows `unhealthy` | Run `sudo docker compose ps` and `curl localhost:8080/health` on the backend. Make sure port 8080 is published. |
| `502 Bad Gateway` from the ALB | The backend container isn't running or isn't healthy yet. Wait for the health checks to pass. |

## Teardown and cleanup

AWS charges for the NAT Gateway, ALB, Elastic IPs and instances while they exist. Tear everything
down when you're finished.

1. On the backend EC2 instance, stop the containers and remove the data:

   ```bash
   cd ~/backend-deployment-assessment
   sudo docker compose down -v
   ```

2. On your machine, destroy all AWS resources:

   ```bash
   cd terraform
   terraform destroy      # type "yes" when prompted
   ```

3. Clean up locally:

   ```bash
   docker compose down -v
   docker rmi muchtodo-backend:latest
   ```

4. In the AWS Console, check that no `startuptech-*` resources remain (VPC, NAT Gateway, Elastic IPs,
   load balancer, instances).

## Security notes

- `terraform.tfvars` (your real IP) and `.env` (JWT secret) are gitignored. Only the `.example`
  files are committed.
- `terraform.tfstate` is committed on purpose, because the assessment requires it. It was checked
  for secrets before committing:
  - It has no attributes marked sensitive (`sensitive_attributes` is empty on all 29 resources).
  - `password_data` is empty.
  - It contains no AWS access keys, no private keys and no database credentials.
  - The only key is the SSH **public** key. It also holds resource IDs and the user data scripts,
    which contain no secrets.

  To re-check it:
  ```bash
  grep -n -i -E 'password|secret|private_key|AKIA|PRIVATE KEY' terraform/terraform.tfstate
  ```
- The backend and MongoDB instances have no public IPs. The only way in is SSH through the bastion,
  and only from the IP in `my_ip`.
- MongoDB port 27017 accepts connections from the backend security group only.

## Evidence

The screenshots are in [`evidence/`](evidence/), numbered to match the assessment table.
Screenshots 2 (`terraform plan`) and 3 (`terraform apply`) were not captured during provisioning.
The resources they would show are in screenshots 4–8 and in the committed `terraform.tfstate`.
`13-ec2-local-health-check.png` is extra evidence for item 13: a `200` from `/health` on the
backend instance itself.

| # | File | Shows |
|---|---|---|
| 1 | `01-terraform-init.png` | `terraform init` succeeds and downloads the provider |
| 4 | `04-vpc-console.png` | VPC `startuptech-vpc`, `10.0.0.0/16` |
| 5 | `05-subnets-console.png` | Four subnets across two AZs |
| 6 | `06-security-groups-*.png` | Inbound rules for all four security groups |
| 7 | `07-ec2-instances.png` | Bastion, Backend, MongoDB running |
| 8 | `08-alb-console.png`, `08-alb-target-group.png` | ALB active, target healthy |
| 9 | `09-docker-image-build.png` | Multi-stage `docker build` |
| 10 | `10-docker-compose-running.png` | Both containers running locally |
| 11 | `11-local-health-check.png` | `200` from `localhost:8080/health` |
| 12 | `12-ssh-backend-via-bastion.png` | local → Bastion → Backend SSH |
| 13 | `13-ec2-docker-compose-running.png`, `13-ec2-local-health-check.png` | Both containers running on EC2, `200` on the instance |
| 14 | `14-alb-public-health-check.png` | Response through the ALB DNS name |
