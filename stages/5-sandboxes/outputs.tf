output "sandboxes" {
  description = "Equipo => { proyecto, numero, subred, expira, ip_psc_endpoint, ip_psc_vector_search }; las IP de PSC son null hasta que se pasa el service attachment"
  value = {
    for n, e in local.equipos : n => {
      proyecto = module.proyecto[n].project_id
      numero   = module.proyecto[n].numero
      subred   = google_compute_subnetwork.equipo[n].id
      expira   = e.expires

      ip_psc_endpoint      = try(module.vertex_endpoints[n].ip_psc, null)
      ip_psc_vector_search = try(google_compute_address.psc_vector_search[n].address, null)
    }
  }
}
