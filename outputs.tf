output "admin_vm_public_ip" {
  description = "Public IP for SSH access to the level-6 VM."
  value       = yandex_compute_instance.admin.network_interface[0].nat_ip_address
}

output "admin_vm_internal_ip" {
  description = "Internal IP of the level-6 VM."
  value       = yandex_compute_instance.admin.network_interface[0].ip_address
}

output "backend_internal_ips" {
  description = "Private IP addresses of the level-8 backend VMs. No public IPs are assigned."
  value = {
    for name, vm in yandex_compute_instance.backend :
    name => vm.network_interface[0].ip_address
  }
}

output "load_balancer_public_ip" {
  description = "Public IPv4 address of the Application Load Balancer."
  value       = yandex_alb_load_balancer.web.listener[0].endpoint[0].address[0].external_ipv4_address[0].address
}
