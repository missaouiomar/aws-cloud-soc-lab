#!/bin/bash
# Cloud SOC lab: creates, installs, demonstrates and deletes the lab in AWS.
# Usage: bash lab.sh <command>      (without a command: shows the help)
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
TF_DIR="$HERE/terraform"
SSH_KEY="$HOME/.ssh/cloud-soc-lab"
SSH_CONF="$HERE/ssh_lab.conf"
KNOWN_HOSTS="$HERE/known_hosts_lab"
VARS="$TF_DIR/terraform.tfvars"
MACHINES="fw-soc fw-victim attacker wazuh shuffle victim"

# Settings you can change: REGION=eu-west-3 bash lab.sh all
REGION="${REGION:-us-east-1}"
ADMIN_CIDR="${ADMIN_CIDR:-}"
REQUESTED="${SMALL_TYPE:+instance_type=\"$SMALL_TYPE\"} ${WAZUH_TYPE:+wazuh_instance_type=\"$WAZUH_TYPE\"}"
REQUESTED="$REQUESTED ${WAZUH_DISK:+wazuh_disk_size=$WAZUH_DISK} ${SHUFFLE_TYPE:+soc_instance_type=\"$SHUFFLE_TYPE\"}"
SMALL_TYPE="${SMALL_TYPE:-t2.micro}"
WAZUH_TYPE="${WAZUH_TYPE:-t2.medium}"
WAZUH_DISK="${WAZUH_DISK:-35}"
SHUFFLE_TYPE="${SHUFFLE_TYPE:-t2.medium}"
# Optional: Discord, Slack or ntfy address that receives a message for each alert of level 10 or higher.
NOTIFY_URL="${NOTIFY_URL:-}"

fail()  { echo "ERROR: $*" >&2; exit 1; }
title() { echo; echo "===== $*"; }

# YES=1 answers yes to every question.
confirm() {
  [ "${YES:-}" = "1" ] && return 0
  echo
  read -r -p "$1 [yes/no] " answer
  [ "$answer" = "yes" ] || { echo "Cancelled."; exit 0; }
}

need_lab() { [ -f "$SSH_CONF" ] || fail "the machines do not exist yet. Run: bash lab.sh all"; }

# Copies a script to a machine and runs it with sudo.
run_on() {
  local machine="$1" script="$2" with=bash; shift 2
  need_lab
  case "$script" in *.py) with=python3 ;; esac
  scp -q -F "$SSH_CONF" "$HERE/scripts/$script" "$machine:/tmp/$script"
  # shellcheck disable=SC2029
  ssh -n -F "$SSH_CONF" "$machine" "sudo $with /tmp/$script $*"
}

check() {
  local tool missing="" free_mb
  for tool in terraform aws ssh scp ssh-keygen curl openssl; do command -v "$tool" >/dev/null || missing="$missing $tool"; done
  [ -z "$missing" ] || fail "tools to install:$missing (see README.md)"
  account="$(aws sts get-caller-identity --query Account --output text 2>/dev/null)" \
    || fail "AWS credentials are missing or expired. Run 'aws configure', or copy those of the AWS Academy session into ~/.aws/credentials"
  # The Terraform provider needs about 1 GB during its installation. Not checked once it is installed.
  if [ -z "$(find "$TF_DIR/.terraform" -name 'terraform-provider-aws*' -size +100000k 2>/dev/null)" ]; then
    free_mb="$(df -Pk "$HERE" | awk 'NR==2 {print int($4 / 1024)}')"
    [ "$free_mb" -ge 3000 ] || echo "WARNING: only $free_mb MB free on this disk. 3 GB is recommended, and the installation of the AWS provider may fail."
  fi
  echo "Tools found. AWS account: ...${account: -4}, region: $REGION"
}

# First zone that offers all the machine types. Empty if AWS does not answer: AWS then chooses.
choose_zone() {
  local t zones="" z
  for t in "$SMALL_TYPE" "$WAZUH_TYPE" "$SHUFFLE_TYPE"; do
    z="$(aws ec2 describe-instance-type-offerings --region "$REGION" --location-type availability-zone \
      --filters "Name=instance-type,Values=$t" --query 'InstanceTypeOfferings[].Location' --output text 2>/dev/null \
      | tr '\t' '\n' | sort -u)" || return 0
    [ -n "$z" ] || { echo "Type $t is not available in $REGION" >&2; return 1; }
    if [ -z "$zones" ]; then zones="$z"; else zones="$(printf '%s\n%s\n' "$zones" "$z" | sort | uniq -d)"; fi
  done
  printf '%s\n' "$zones" | sed -n 1p
}

set_var() { sed "s#^$1 *=.*#$1 = $2#" "$VARS" > "$VARS.tmp" && mv "$VARS.tmp" "$VARS"; }
get_var() { sed -nE "s/^$1 *= *\"?([^\"]*)\"?\$/\1/p" "$VARS" 2>/dev/null || true; }

check_notify_url() {
  [ -z "$NOTIFY_URL" ] || [[ "$NOTIFY_URL" =~ ^https://[A-Za-z0-9._~/?=\&%:-]+$ ]] || fail "NOTIFY_URL must be an https:// address"
}

write_settings() {
  local ip="$ADMIN_CIDR" zone r
  if [ -z "$ip" ]; then
    ip="$(curl -4 -fsS -m 10 https://checkip.amazonaws.com)/32" || fail "public IP address not found. Run again with ADMIN_CIDR=x.x.x.x/32"
  fi
  if [ ! -f "$SSH_KEY" ]; then
    mkdir -p "$HOME/.ssh"; chmod 700 "$HOME/.ssh"
    ssh-keygen -q -t ed25519 -N '' -C cloud-soc-lab -f "$SSH_KEY"
    echo "SSH key created: $SSH_KEY"
  fi
  # Lab already created: only the IP address and the sizes requested explicitly change.
  if [ -f "$VARS" ] && grep -q '"type": "aws_subnet"' "$TF_DIR/terraform.tfstate" 2>/dev/null; then
    REGION="$(get_var region)"
    set_var admin_cidr "\"$ip\""
    for r in $REQUESTED; do set_var "${r%%=*}" "${r#*=}"; done
    return 0
  fi
  zone="$(choose_zone)" || fail "choose another region, or other types with SMALL_TYPE, WAZUH_TYPE and SHUFFLE_TYPE"
  umask 077
  {
    echo "region = \"$REGION\""
    [ -z "$zone" ] || echo "zone = \"$zone\""
    echo "admin_cidr = \"$ip\""
    echo "ssh_public_key_path = \"$SSH_KEY.pub\""
    echo "instance_type = \"$SMALL_TYPE\""
    echo "wazuh_instance_type = \"$WAZUH_TYPE\""
    echo "wazuh_disk_size = $WAZUH_DISK"
    echo "soc_instance_type = \"$SHUFFLE_TYPE\""
  } > "$VARS"
}

# A new AWS Academy session can use another account than the one in the Terraform state.
check_state_account() {
  local old
  # Read from the address (ARN) of the lab's VPC: the state also holds the account of Amazon, which owns the system image.
  old="$(grep -oE 'arn:aws[a-z-]*:ec2:[a-z0-9-]+:[0-9]{12}:vpc/' "$TF_DIR/terraform.tfstate" 2>/dev/null | grep -oE '[0-9]{12}' | sed -n 1p || true)"
  if [ -n "$old" ] && [ "$old" != "$account" ]; then
    fail "this folder describes a lab created in account ...${old: -4}, not in ...${account: -4}. Start again from a fresh copy of this folder."
  fi
}

# Two labs at once exceed the usual AWS limits (5 Elastic IP addresses per region).
check_other_lab() {
  local tag others
  if grep -q '"mode": "managed"' "$TF_DIR/terraform.tfstate" 2>/dev/null; then return 0; fi
  for tag in "tag:Project,Values=cloud-soc-lab" "tag:Projet,Values=soc-cloud"; do
    others="$(aws ec2 describe-instances --region "$REGION" --output text --query 'Reservations[].Instances[].InstanceId' \
      --filters "Name=$tag" Name=instance-state-name,Values=pending,running,stopping,stopped 2>/dev/null || true)"
    [ -z "$others" ] || fail "another copy of this lab already exists in this account ($REGION). Delete it first, from its own folder."
  done
}

deploy() {
  local plan="$TF_DIR/lab.tfplan" summary
  check; check_state_account; check_other_lab; write_settings
  cd "$TF_DIR"
  umask 077
  if ! terraform init -input=false -no-color > "$HERE/terraform-init.log" 2>&1; then
    cat "$HERE/terraform-init.log" >&2
    fail "terraform init failed, see the message above. Nothing was changed in AWS. Fix the cause and run the same command again"
  fi
  terraform plan -input=false -no-color -out="$plan" >/dev/null || fail "terraform plan failed (message above)"
  summary="$(terraform show -no-color "$plan" | grep -E '^Plan:|^No changes|^  # .* (must be replaced|will be destroyed)' || true)"
  echo "$summary"
  if ! grep -q '^No changes' <<< "$summary"; then
    confirm "Create these resources in account ...${account: -4}? They are billed until you run: bash lab.sh destroy"
  fi
  if ! terraform apply -input=false -no-color "$plan" > "$HERE/deploy.log" 2>&1; then
    rm -f "$plan"; grep -A6 'Error:' "$HERE/deploy.log" || tail -n 20 "$HERE/deploy.log"
    fail "some resources were not created. Fix the cause and run the same command again: what exists is kept."
  fi
  rm -f "$plan"
  grep 'Apply complete' "$HERE/deploy.log" || true
  cd "$HERE"
  configure_ssh
}

tf_output() { (cd "$TF_DIR" && terraform output -raw "$1"); }

configure_ssh() {
  local a b c d e f
  a="$(tf_output fw_soc_public_ip)";  b="$(tf_output fw_victim_public_ip)"; c="$(tf_output attacker_public_ip)"
  d="$(tf_output wazuh_private_ip)";  e="$(tf_output shuffle_private_ip)";  f="$(tf_output victim_private_ip)"
  # New lab: the old machine fingerprints are no longer valid.
  if ! grep -qF "HostName $a" "$SSH_CONF" 2>/dev/null; then rm -f "$KNOWN_HOSTS"; fi
  cat > "$SSH_CONF" <<CONF
Host *
  User ec2-user
  IdentityFile "$SSH_KEY"
  IdentitiesOnly yes
  StrictHostKeyChecking accept-new
  UserKnownHostsFile "$KNOWN_HOSTS"
  ConnectTimeout 15
  ServerAliveInterval 30

Host fw-soc
  HostName $a
Host fw-victim
  HostName $b
Host attacker
  HostName $c
Host wazuh
  HostName $d
  ProxyCommand ssh -F "$SSH_CONF" -W %h:%p fw-soc
Host shuffle
  HostName $e
  ProxyCommand ssh -F "$SSH_CONF" -W %h:%p fw-soc
Host victim
  HostName $f
  ProxyCommand ssh -F "$SSH_CONF" -W %h:%p fw-victim
CONF
  check_ssh 300
}

# Tests the six machines; waits at most $1 seconds in total for those still starting.
check_ssh() {
  local end=$((SECONDS + $1)) m out missing=""
  for m in $MACHINES; do
    while true; do
      if out="$(ssh -n -o BatchMode=yes -F "$SSH_CONF" "$m" true 2>&1)"; then echo "OK      $m"; break; fi
      if [ "$SECONDS" -ge "$end" ]; then
        echo "FAILED  $m: $(tail -n 1 <<< "$out")"; missing="$missing $m"; break
      fi
      sleep 10
    done
  done
  [ -z "$missing" ] || fail "cannot reach:$missing. If your public IP address changed, run: bash lab.sh deploy"
}

reach_wazuh() { ssh -n -F "$SSH_CONF" victim "ping -c 1 -W 2 10.1.2.10" >/dev/null 2>&1; }

configure_firewalls() {
  local ip_soc ip_victim key i
  if reach_wazuh; then echo "OK      the tunnel is already up"; return 0; fi
  ip_soc="$(tf_output fw_soc_public_ip)"
  ip_victim="$(tf_output fw_victim_public_ip)"
  key="$(openssl rand -hex 32)"
  scp -q -F "$SSH_CONF" "$HERE/scripts/10-configure-firewall.sh" fw-soc:/tmp/
  scp -q -F "$SSH_CONF" "$HERE/scripts/10-configure-firewall.sh" fw-victim:/tmp/
  # shellcheck disable=SC2029
  printf '%s\n' "$key" | ssh -F "$SSH_CONF" fw-soc "sudo bash /tmp/10-configure-firewall.sh soc $ip_victim"
  # shellcheck disable=SC2029
  printf '%s\n' "$key" | ssh -F "$SSH_CONF" fw-victim "sudo bash /tmp/10-configure-firewall.sh victim $ip_soc"
  echo "Waiting for the tunnel (up to 1 minute)..."
  for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
    if reach_wazuh; then echo "OK      victim reaches wazuh through the tunnel"; return 0; fi
    sleep 5
  done
  fail "the tunnel does not work after $i attempts. Details: bash lab.sh network"
}

install() {
  local pid_w pid_s rw=0 rs=0 ra=1 out
  need_lab
  title "Firewalls and IPsec tunnel"
  check_ssh 60
  configure_firewalls
  title "Wazuh and Shuffle (about 10 to 20 minutes)"
  echo "Installing both at the same time. Progress: install-wazuh.log and install-shuffle.log"
  run_on wazuh 03-install-wazuh.sh > "$HERE/install-wazuh.log" 2>&1 & pid_w=$!
  run_on shuffle 05-install-shuffle.sh > "$HERE/install-shuffle.log" 2>&1 & pid_s=$!
  wait "$pid_w" || rw=$?
  tail -n 6 "$HERE/install-wazuh.log"
  if [ "$rw" -eq 0 ]; then
    title "Suricata and agent on victim"
    ra=0
    { run_on victim 14-install-suricata.sh && run_on victim 04-install-agent.sh 10.1.2.10; } > "$HERE/install-agent.log" 2>&1 || ra=1
    tail -n 2 "$HERE/install-agent.log"
  fi
  wait "$pid_s" || rs=$?
  title "Shuffle"
  tail -n 7 "$HERE/install-shuffle.log"
  [ $((rw + ra + rs)) -eq 0 ] || fail "an installation failed (see the install-*.log files). Run again: bash lab.sh install"
  title "Shuffle workflow and connection with Wazuh"
  if [ -n "$NOTIFY_URL" ]; then
    # Sent on standard input: the address is a secret and must not appear in "ps".
    printf '%s\n' "$NOTIFY_URL" | ssh -F "$SSH_CONF" shuffle "sudo sh -c 'umask 077; cat > /opt/shuffle/notify_url'"
  fi
  out="$(run_on shuffle 06-create-shuffle-workflow.py)" || { echo "$out"; fail "the Shuffle workflow was not created"; }
  echo "$out"
  # Two webhooks when notifications are on, so the split into words is wanted.
  # shellcheck disable=SC2046
  run_on wazuh 07-connect-wazuh-shuffle.sh $(tail -n 1 <<< "$out")
}

demo() {
  local start
  need_lab
  title "Preparing the agent"
  run_on victim 11-wait-agent.sh
  start="$(ssh -n -F "$SSH_CONF" wazuh "date -u +%Y-%m-%dT%H:%M:%S")"
  title "1. SQL injection and web page discovery"; run_on attacker 08-attack.sh web
  title "2. Port scan";                             run_on attacker 08-attack.sh scan
  title "3. Change to a monitored file";           run_on victim 09-intrusion.sh file
  title "4. New account";                          run_on victim 09-intrusion.sh account
  title "5. SSH brute force, then block";          run_on attacker 08-attack.sh ssh
  sleep 30
  title "Alerts raised in Wazuh"
  run_on wazuh 12-check-alerts.py "$start" || echo "Some alerts are missing. If the previous attack was less than 5 minutes ago, the attacker may still have been blocked: run the demo again later."
  title "Runs in Shuffle"
  run_on shuffle 06-create-shuffle-workflow.py --list
  run_on victim 09-intrusion.sh cleanup >/dev/null
}

passwords() {
  need_lab
  echo "Wazuh:   https://localhost:8443   user: admin"
  printf '         password: '
  ssh -n -F "$SSH_CONF" wazuh "sudo tar -xOf /root/wazuh-install-files.tar wazuh-install-files/wazuh-passwords.txt" \
    | grep -A1 "'admin'" | sed -nE "s/.*password: '(.*)'.*/\1/p" | sed -n 1p
  echo "Shuffle: http://localhost:3001    user: admin"
  printf '         password: '
  ssh -n -F "$SSH_CONF" shuffle "sudo sed -n 's/^SHUFFLE_DEFAULT_PASSWORD=//p' /opt/shuffle/.env"
}

usage() {
  cat <<'HELP'
Main commands:
  check       checks the tools and the AWS credentials (creates nothing)
  all         creates the lab, installs everything and runs the attacks (about 25 minutes)
  open        shows the passwords and opens access to the Wazuh and Shuffle interfaces
  destroy     deletes all the AWS resources of the lab

Step by step:
  deploy      creates the network and machines with Terraform
  install     configures the firewalls, installs Wazuh, Shuffle and the agent, and connects them
  demo        runs the attacks and checks the alerts
  attack <ssh|scan|web>               one attack only
  intrusion <file|account|cleanup>    one action on the victim only
  alerts      shows the last alerts of level 5 or higher
  evidence    copies the alerts and system states to the evidence folder
  network     tests the network and the tunnel
HELP
}

command="${1:-help}"; [ $# -gt 0 ] && shift
check_notify_url

case "$command" in
  help|-h|--help) usage ;;
  check)   check ;;
  deploy)  deploy ;;
  install) install ;;
  demo)    demo ;;
  all)
    deploy; install; demo
    title "Finished"
    echo "See the interfaces:  bash lab.sh open"
    echo "Delete everything:   bash lab.sh destroy" ;;

  open)
    passwords
    echo
    echo "Keep this window open. The browser warning about the certificate is normal. Ctrl+C to close."
    ssh -N -F "$SSH_CONF" -o ExitOnForwardFailure=yes -L 8443:localhost:443 -L 3001:10.1.2.20:3001 wazuh ;;

  attack)
    case "${1:-}" in ssh|scan|web) ;; *) fail "choose: ssh, scan or web" ;; esac
    run_on attacker 08-attack.sh "$1" ;;

  intrusion)
    case "${1:-}" in file|account|cleanup) ;; *) fail "choose: file, account or cleanup" ;; esac
    run_on victim 09-intrusion.sh "$1" ;;

  alerts) run_on wazuh 13-show-alerts.sh ;;

  network)
    for m in fw-soc fw-victim; do title "$m"; run_on "$m" 01-check-firewall.sh; done
    title "victim to wazuh";  run_on victim 02-test-network.sh 10.1.2.10
    title "wazuh to victim";  run_on wazuh 02-test-network.sh 10.2.2.10
    title "shuffle to wazuh"; run_on shuffle 02-test-network.sh 10.1.2.10 ;;

  evidence)
    need_lab
    folder="$HERE/evidence/$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$folder"
    save() { # file, machine, command
      # shellcheck disable=SC2029
      if ssh -n -F "$SSH_CONF" "$2" "$3" > "$folder/$1" 2>&1; then echo "OK      $1"; else echo "FAILED  $1"; fi
    }
    save alerts.json        wazuh     "sudo tail -n 20000 /var/ossec/logs/alerts/alerts.json"
    save agents.txt         wazuh     "sudo /var/ossec/bin/agent_control -l"
    save wazuh-services.txt wazuh     "systemctl is-active wazuh-indexer wazuh-manager wazuh-dashboard; rpm -q wazuh-manager"
    save shuffle.txt        shuffle   "cd /opt/shuffle && sudo docker compose ps"
    save block.txt          victim    "sudo cat /var/ossec/logs/active-responses.log"
    save tunnel-soc.txt     fw-soc    "sudo ipsec trafficstatus; sudo nft list table inet lab"
    save tunnel-victim.txt  fw-victim "sudo ipsec trafficstatus; sudo nft list table inet lab"
    echo "Evidence saved: $folder" ;;

  destroy)
    check; check_state_account
    [ -f "$TF_DIR/terraform.tfstate" ] || fail "no lab was created from this folder"
    confirm "Delete all the AWS resources of the lab in account ...${account: -4}?"
    (cd "$TF_DIR" && terraform destroy -input=false -no-color -auto-approve) || fail "deletion incomplete: run the same command again"
    rm -f "$SSH_CONF" "$KNOWN_HOSTS"
    echo "Everything is deleted. The SSH key $SSH_KEY can be removed." ;;

  *) usage; exit 1 ;;
esac
