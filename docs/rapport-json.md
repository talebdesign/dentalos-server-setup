# Rapport JSON — schéma `dentalos-server-check/1`

Produit par `dentalos-server-check --json` (stdout) et à chaque diagnostic dans
`/var/log/dentalos-server/reports/check-<UTC>.json` (600, lien `latest.json`). Destiné à DentalOS Dashboard.
**Aucun secret** (ni `.env`, ni clé, ni mot de passe, ni clé d'enrôlement).

```jsonc
{
  "schema": "dentalos-server-check/1",
  "tool": { "name": "DentalOS Server Setup", "version": "1.0.0-rc.3" },
  "generated_at": "2026-12-11T15:00:00Z",
  "verdict": "READY | READY WITH WARNINGS | NOT READY",
  "counts": { "ok": 0, "warn": 0, "fail_blocking": 0, "fail_recommended": 0 },
  "server": { "hostname": "", "os": "", "kernel": "", "arch": "x86_64", "cpu": "", "cores": 0, "ram_mib": 0 },
  "resources": { "ram_available_mib": 0, "root_free_gib": 0, "load1": 0.0 },
  "reboot_required": false,
  "versions": { "docker-ce": "5:29…", "tailscale": "…", "…": "absent" },
  "applications": [ {
      "id": "", "kind": "dentalos-local", "user": "", "uid": 0, "gid": 0,
      "subuid_start": 0, "subgid_start": 0, "sub_count": 65536, "docker_socket": "/run/user/<uid>/docker.sock",
      "home": "", "port_base": 61000, "port_end": 61099, "subnet_prefix": "10.249.64", "docker_pool": "10.200.0.0/16",
      "expose": "54/tcp:lan", "bind_addresses": "", "tailscale_service": "svc:…", "backend_port": 61053,
      "memory_max": "6G", "cpu_quota": "250%", "tasks_max": 4096, "backup_dir": "", "services": "", "status": "prepared",
      "docker_networks": [ { "name": "", "subnets": "" } ] } ],
  "unmanaged_environments": [ { "user": "", "uid": 0, "linger": true, "subuid": "start+count", "rootless_socket": true, "dentalos_profile": "dentalos:<instance>/<port_base>", "reasons": "linger,socket,profile,rootless-data,listener" } ],
  "listeners": [ { "proto": "tcp", "address": "", "port": 0, "uid": 0, "process": "" } ],
  "checks": [ { "step": "01", "id": "cpu-arch", "level": "block | reco | info", "status": "OK | WARN | FAIL | INFO | SKIP", "message": "" } ]
}
```

Règle du verdict : un `FAIL` de niveau `block` → `NOT READY` ; sinon un `WARN` ou un `FAIL` de niveau `reco` →
`READY WITH WARNINGS` ; sinon `READY`. Jamais `READY` si un contrôle indispensable échoue.
Codes de sortie : 0, 10, 3. Champs ajoutés dans une version compatible ; suppression ou changement de sens =
`dentalos-server-check/2`.
