# HW4 — Yandex Cloud Terraform (levels 6 and 8)

This configuration is an implementation draft for the assignment in `../README.md`.
It creates only the level-6 and level-8 infrastructure. It does **not** implement level 10.

## Architecture

- One new VPC network.
- Three subnets:
  - `ru-central1-a`: public SSH/admin VM for the level-6 demonstration.
  - `ru-central1-d` and `ru-central1-e`: private backend VMs.
- One small Ubuntu admin VM with a public IP; SSH is restricted to `allowed_ssh_cidr`.
- Two private Ubuntu backend VMs, each with 1 vCPU, 2 GB RAM and a 10 GB HDD.
- The existing assignment's `code/simple_web/server.py` is installed on each backend through cloud-init and started by systemd.
- One external Yandex Application Load Balancer with an HTTP listener, backend group and `/health` checks.
- Backend VMs have **no public IP**. Their application port 8080 accepts connections only from the ALB security group. The ALB security group allows public HTTP on port 80, its health-check traffic on port 30080, and outbound application traffic to backend subnet CIDRs on port 8080. The admin VM is not an allowed source for backend port 8080.

The VMs are deliberately distributed across zones `a`, `d`, and `e`: the quota screenshots showed a per-zone vCPU allowance of 2 in those zones. The two backends are in zones `d` and `e`, matching the ALB allocation locations.

## Cost and safety

Creating resources can incur charges even when the grant/credit balance is zero or not visible. The load balancer, public IPs, disks and running VMs may be billable. Keep the deployment only for the demonstration and destroy it afterwards.

**No cloud resources have been created by preparing these files.** Do not run `terraform apply` until you have checked the current grant, pricing and estimated plan. Never commit credentials, private SSH keys, `terraform.tfstate`, or `terraform.tfvars`.

## Prerequisites

1. An active Yandex Cloud billing account and a folder where you are allowed to create Compute, VPC and Application Load Balancer resources.
2. Terraform CLI `>= 1.5`.
3. Yandex Cloud CLI (`yc`) or another supported authentication method for the Terraform provider.
4. An SSH key pair. The configuration needs only the public key.
5. Your current public IP in CIDR notation, usually `/32`.

Authenticate the Yandex Cloud provider using the supported `YC_TOKEN` environment variable or the provider's documented authentication method. Do not put access tokens in `.tf` or `.tfvars` files.

## Configure

From this directory:

```bash
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`:

- `cloud_id`: cloud ID from the Yandex Cloud console.
- `folder_id`: folder ID selected for the assignment.
- `ssh_public_key_path`: path to your public SSH key.
- `allowed_ssh_cidr`: your public IP, e.g. `198.51.100.25/32`.

Use an absolute path to the public key (Terraform does not expand `~`). On Windows, for example:
`C:/Users/you/.ssh/id_ed25519.pub`; on macOS/Linux, for example `/home/you/.ssh/id_ed25519.pub`.

The private key must remain on your computer and must never be uploaded or committed.

## Validate and review (no resources are created)

```bash
terraform init
terraform fmt -recursive
terraform validate
terraform plan
```

`terraform plan` is read-only with respect to infrastructure: it previews changes. Review the plan carefully. It should include one VPC, three subnets, security groups, three VMs, target/backend groups, router, virtual host and one ALB.

Before any apply, confirm:
- the folder and cloud IDs are correct;
- the plan uses only zones `ru-central1-a`, `ru-central1-d`, and `ru-central1-e`;
- backend VMs have `nat = false`;
- only the admin VM has a public IP;
- SSH ingress is limited to your `/32`;
- backend TCP/8080 ingress is restricted to the ALB security group;
- estimated costs fit within the remaining grant/budget.

## Apply (manual approval required)

Only after the plan and costs have been reviewed:

```bash
terraform apply
```

Terraform will ask for confirmation. Do not approve unless you explicitly accept the resources and costs.

## Level 6 verification

Get the admin VM IP from Terraform output:

```bash
terraform output -raw admin_vm_public_ip
```

Connect:

```bash
ssh ubuntu@<ADMIN_PUBLIC_IP>
hostname
ip -brief address
```

Record the subnet CIDR (`10.44.1.0/24`), internal IP and public IP for the report.

## Level 8 verification

Get the ALB address:

```bash
terraform output -raw load_balancer_public_ip
```

From your computer, repeat:

```bash
curl http://<ALB_PUBLIC_IP>/
curl http://<ALB_PUBLIC_IP>/
curl http://<ALB_PUBLIC_IP>/
```

Responses should identify both `backend-d` and `backend-e` over repeated requests. The health endpoint used by the ALB is `/health`; it returns HTTP 200 with a JSON status. The ALB backend group checks this path every 3 seconds and marks a backend unhealthy after two consecutive failed checks.

The backend IPs are available with:

```bash
terraform output backend_internal_ips
```

To demonstrate that direct access is blocked, SSH to the admin VM and try:

```bash
curl --connect-timeout 3 http://<BACKEND_PRIVATE_IP>:8080/
```

This should fail because the admin VM is not an allowed source in the backend security group. The backends have no public IPs.

For the health-check demonstration, stop the service on one backend through the Yandex Cloud serial console or another approved administrative path, wait for the ALB health checks to mark it unhealthy, and repeat requests to the ALB. Only the healthy backend should respond. Restart the service afterwards. To inspect cloud-init or the service on a backend, use the serial console and check `cloud-init status --long`, `systemctl status hw4-web`, and `journalctl -u hw4-web`; the application starts from the packaged Python standard library and does not need package installation or a public IP.

## Destroy

After collecting all screenshots and evidence, remove the resources to stop ongoing charges:

```bash
terraform destroy
```

Review the destroy plan and confirm only the HW4 resources are removed. Do not delete unrelated pre-existing resources.

## Evidence checklist

- [ ] Console screenshot showing cloud/folder.
- [ ] VPC and subnet screenshots.
- [ ] Admin VM details showing subnet and public/internal IP.
- [ ] SSH session with `hostname` and `ip -brief address`.
- [ ] ALB, listener, target group, backend group and health-check screenshots.
- [ ] Repeated ALB requests showing both backend identities.
- [ ] Health-check failover after stopping one backend service.
- [ ] Backend VM details showing no public IP.
- [ ] Backend security group rules and failed direct request from admin VM.
- [ ] Terraform `.tf` files and this README.
