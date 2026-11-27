output "sandboxes" {
  description = "Equipo => { proyecto, numero, subred, expira }"
  value = {
    for n, e in local.equipos : n => {
      proyecto = module.proyecto[n].project_id
      numero   = module.proyecto[n].numero
      subred   = google_compute_subnetwork.equipo[n].id
      expira   = e.expires
    }
  }
}
