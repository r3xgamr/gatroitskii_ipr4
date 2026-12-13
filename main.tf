locals {
  # The quota screenshots show available Compute capacity in zones a, d and e.
  # Keep one 1-vCPU VM in each zone to stay within the per-zone quota.
  admin_zone = "ru-central1-a"

  backend_subnets = {
    d = {
      zone = "ru-central1-d"
      cidr = "10.44.2.0/24"
    }
    e = {
      zone = "ru-central1-e"
      cidr = "10.44.3.0/24"
    }
  }

  backends = {
    backend-d = {
      zone       = "ru-central1-d"
      subnet_key = "d"
    }
    backend-e = {
      zone       = "ru-central1-e"
      subnet_key = "e"
    }
  }
}

data "yandex_compute_image" "ubuntu" {
  family = "ubuntu-2204-lts"
}

resource "yandex_vpc_network" "hw4" {
  name = "${var.name_prefix}-network"
}

resource "yandex_vpc_subnet" "admin" {
  name           = "${var.name_prefix}-admin-subnet"
  zone           = local.admin_zone
  network_id     = yandex_vpc_network.hw4.id
  v4_cidr_blocks = ["10.44.1.0/24"]
}

resource "yandex_vpc_subnet" "backend" {
  for_each       = local.backend_subnets
  name           = "${var.name_prefix}-backend-${each.key}"
  zone           = each.value.zone
  network_id     = yandex_vpc_network.hw4.id
  v4_cidr_blocks = [each.value.cidr]
}

# Level 6: SSH-accessible Linux VM in our own VPC/subnet.
resource "yandex_vpc_security_group" "admin" {
  name       = "${var.name_prefix}-admin-sg"
  network_id = yandex_vpc_network.hw4.id

  ingress {
    description    = "SSH only from the user's IP"
    protocol       = "TCP"
    port           = 22
    v4_cidr_blocks = [var.allowed_ssh_cidr]
  }

  egress {
    description    = "Outbound traffic"
    protocol       = "ANY"
    from_port      = 1
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "admin" {
  name        = "${var.name_prefix}-admin"
  hostname    = "${var.name_prefix}-admin"
  zone        = local.admin_zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 10
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.admin.id
    nat                = true
    security_group_ids = [yandex_vpc_security_group.admin.id]
  }

  metadata = {
    ssh-keys = "ubuntu:${trimspace(file(var.ssh_public_key_path))}"
  }

  scheduling_policy {
    preemptible = false
  }
}

# Level 8: private backend VMs. They have no public/NAT IP addresses.
resource "yandex_vpc_security_group" "alb" {
  name       = "${var.name_prefix}-alb-sg"
  network_id = yandex_vpc_network.hw4.id

  ingress {
    description    = "Public HTTP listener"
    protocol       = "TCP"
    port           = 80
    v4_cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description       = "Application Load Balancer health checks"
    protocol          = "TCP"
    port              = 30080
    predefined_target = "loadbalancer_healthchecks"
  }

  egress {
    description    = "Forward HTTP requests to private backends"
    protocol       = "TCP"
    from_port      = 8080
    to_port        = 8080
    v4_cidr_blocks = [for subnet in local.backend_subnets : subnet.cidr]
  }
}

resource "yandex_vpc_security_group" "backend" {
  name       = "${var.name_prefix}-backend-sg"
  network_id = yandex_vpc_network.hw4.id

  ingress {
    description       = "Application traffic only from the ALB security group"
    protocol          = "TCP"
    port              = 8080
    security_group_id = yandex_vpc_security_group.alb.id
  }

  egress {
    description    = "Outbound traffic"
    protocol       = "ANY"
    from_port      = 1
    to_port        = 65535
    v4_cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "yandex_compute_instance" "backend" {
  for_each    = local.backends
  name        = "${var.name_prefix}-${each.key}"
  hostname    = "${var.name_prefix}-${each.key}"
  zone        = each.value.zone
  platform_id = "standard-v3"

  resources {
    cores         = 2
    memory        = 2
    core_fraction = 20
  }

  boot_disk {
    initialize_params {
      image_id = data.yandex_compute_image.ubuntu.id
      type     = "network-hdd"
      size     = 10
    }
  }

  network_interface {
    subnet_id          = yandex_vpc_subnet.backend[each.value.subnet_key].id
    nat                = false
    security_group_ids = [yandex_vpc_security_group.backend.id]
  }

  metadata = {
    user-data = templatefile("${path.module}/cloud-init-backend.yaml.tftpl", {
      instance_name = each.key
      server_script = file("${path.module}/../code/simple_web/server.py")
    })
  }

  scheduling_policy {
    preemptible = false
  }
}

resource "yandex_alb_target_group" "backends" {
  name = "${var.name_prefix}-target-group"

  dynamic "target" {
    for_each = yandex_compute_instance.backend
    content {
      subnet_id  = yandex_vpc_subnet.backend[local.backends[target.key].subnet_key].id
      ip_address = target.value.network_interface[0].ip_address
    }
  }
}

resource "yandex_alb_backend_group" "web" {
  name = "${var.name_prefix}-backend-group"

  http_backend {
    name             = "simple-web"
    weight           = 1
    port             = 8080
    target_group_ids = [yandex_alb_target_group.backends.id]

    healthcheck {
      timeout             = "1s"
      interval            = "3s"
      healthy_threshold   = 2
      unhealthy_threshold = 2
      healthcheck_port    = 8080

      http_healthcheck {
        path = "/health"
      }
    }
  }
}

resource "yandex_alb_http_router" "web" {
  name = "${var.name_prefix}-http-router"
}

resource "yandex_alb_virtual_host" "web" {
  name           = "${var.name_prefix}-virtual-host"
  http_router_id = yandex_alb_http_router.web.id
  authority      = ["*"]

  route {
    name = "all-paths"

    http_route {
      http_match {
        path {
          prefix = "/"
        }
      }

      http_route_action {
        backend_group_id = yandex_alb_backend_group.web.id
        timeout          = "5s"
      }
    }
  }
}

resource "yandex_alb_load_balancer" "web" {
  name               = "${var.name_prefix}-alb"
  network_id         = yandex_vpc_network.hw4.id
  security_group_ids = [yandex_vpc_security_group.alb.id]

  allocation_policy {
    location {
      zone_id   = "ru-central1-d"
      subnet_id = yandex_vpc_subnet.backend["d"].id
    }

    location {
      zone_id   = "ru-central1-e"
      subnet_id = yandex_vpc_subnet.backend["e"].id
    }
  }

  listener {
    name = "http"

    endpoint {
      address {
        external_ipv4_address {}
      }
      ports = [80]
    }

    http {
      handler {
        http_router_id = yandex_alb_http_router.web.id
      }
    }
  }
}
