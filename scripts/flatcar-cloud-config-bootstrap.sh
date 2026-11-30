#!/bin/bash
set -eu

FQDN="$(sed -n 's/.*[[:space:]]FQDN=\([^[:space:]]*\).*/\1/p' /proc/cmdline)"
SSH_KEY_B64="$(sed -n 's/.*[[:space:]]sshkey-b64=\([^[:space:]]*\).*/\1/p' /proc/cmdline)"

if [[ ! "$FQDN" =~ ^[A-Za-z0-9.-]+$ || -z "$SSH_KEY_B64" ]]; then
  echo "Missing or invalid FQDN or SSH key in kernel command line." >&2
  exit 1
fi

SSH_PUBLIC_KEY="$(printf '%s' "$SSH_KEY_B64" | base64 -d | awk '{print $1, $2}')"
case "$SSH_PUBLIC_KEY" in
  ssh-* | ecdsa-* | sk-*) ;;
  *)
    echo "The decoded SSH key does not have a supported key type." >&2
    exit 1
    ;;
esac

cat > /tmp/flatcar-cloud-config.yaml <<EOF
#cloud-config
ssh_authorized_keys:
  - "${SSH_PUBLIC_KEY}"
write_files:
  - path: /opt/step-ca/Caddyfile
    permissions: "0644"
    content: |
      \${FQDN} {
        reverse_proxy https://127.0.0.1:9000 {
          transport http {
            tls
            tls_server_name \${FQDN}
            tls_trust_pool file /etc/caddy/root_ca.crt
          }
        }
      }
  - path: /etc/systemd/system/locksmithd.service.d/10-reboot-window.conf
    permissions: "0644"
    content: |
      [Service]
      Environment="LOCKSMITHD_REBOOT_STRATEGY=reboot"
      Environment="LOCKSMITHD_REBOOT_WINDOW_START=02:30"
      Environment="LOCKSMITHD_REBOOT_WINDOW_LENGTH=1h"
coreos:
  units:
    - name: docker.service
      command: start
      enable: true
    - name: step-ca.service
      content: |
        [Unit]
        Description=step-ca certificate authority
        Requires=docker.service
        After=docker.service
        [Service]
        Restart=always
        RestartSec=10
        ExecStartPre=-/usr/bin/docker rm -f step-ca
        ExecStartPre=/usr/bin/docker pull smallstep/step-ca:latest
        ExecStart=/usr/bin/docker run --rm --name step-ca --network host --volume /opt/step-ca/step:/home/step smallstep/step-ca config/ca.json --password-file /home/step/secrets/intermediate_ca_password
        ExecStop=/usr/bin/docker stop --time 10 step-ca
        [Install]
        WantedBy=multi-user.target
    - name: caddy.service
      content: |
        [Unit]
        Description=Caddy HTTPS reverse proxy
        Requires=step-ca.service docker.service
        After=step-ca.service docker.service
        [Service]
        Restart=always
        RestartSec=10
        ExecStartPre=-/usr/bin/docker rm -f caddy
        ExecStartPre=/usr/bin/docker volume create caddy_data
        ExecStartPre=/usr/bin/docker pull caddy:2
        ExecStart=/usr/bin/docker run --rm --name caddy --network host --env FQDN=\${FQDN} --volume /opt/step-ca/Caddyfile:/etc/caddy/Caddyfile:ro --volume /opt/step-ca/step/certs/root_ca.crt:/etc/caddy/root_ca.crt:ro --volume caddy_data:/data --volume caddy_config:/config caddy:2
        ExecStop=/usr/bin/docker stop --time 10 caddy
        [Install]
        WantedBy=multi-user.target
EOF

sudo flatcar-install -d /dev/vda -c /tmp/flatcar-cloud-config.yaml
sudo reboot
