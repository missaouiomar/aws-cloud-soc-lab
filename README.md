# Cloud SOC lab on AWS

[![Checks](https://github.com/missaouiomar/aws-cloud-soc-lab/actions/workflows/checks.yml/badge.svg)](https://github.com/missaouiomar/aws-cloud-soc-lab/actions/workflows/checks.yml) ![AWS](https://img.shields.io/badge/Cloud-AWS-orange) ![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC) ![Wazuh](https://img.shields.io/badge/SIEM-Wazuh%204.14-blue) ![Shuffle](https://img.shields.io/badge/SOAR-Shuffle%202.3-ff6600) ![IPsec](https://img.shields.io/badge/VPN-IPsec%20IKEv2-green)

A small Security Operations Center that one command builds, attacks and checks. Wazuh monitors a target machine through an IPsec tunnel, sends serious alerts to Shuffle, and blocks an SSH brute force automatically.

**Author:** Omar Missaoui, Master's student in Network Services and Security, ISITCom, Tunisia

**[Read the full report (PDF, 11 pages)](docs/cloud-soc-lab-report.pdf)**

## Highlights

- **Infrastructure as code:** 53 AWS resources in Terraform, including 2 VPCs, 6 EC2 machines and 5 security groups.
- **Secure network:** two Linux firewalls with nftables, NAT and an IPsec IKEv2 tunnel. The Wazuh, Shuffle and victim machines have no public address.
- **Detection and response:** Wazuh detected five of the six attack scenarios, within about 3 seconds. The attacker is blocked for 5 minutes after an SSH brute force.
- **Automation:** one command deploys, installs, attacks and checks the alerts in less than 25 minutes. Another one deletes everything.

## Architecture

```mermaid
flowchart LR
    subgraph SOC["SOC site, VPC 10.1.0.0/16"]
        SH["shuffle<br/>10.1.2.20"]
        W["wazuh<br/>10.1.2.10"]
        FS["fw-soc"]
    end
    subgraph VIC["Victim site, VPC 10.2.0.0/16"]
        FV["fw-victim"]
        V["victim<br/>10.2.2.10"]
        A["attacker"]
    end
    A -->|attacks| V
    V -->|agent events| FV
    FV ==>|IPsec tunnel| FS
    FS --> W
    W -->|"alerts, level 7 or higher"| SH
```

| Site | Machine | Role |
| --- | --- | --- |
| SOC (10.1.0.0/16) | fw-soc | Firewall and IPsec tunnel |
| SOC | wazuh (10.1.2.10) | Detection and dashboard |
| SOC | shuffle (10.1.2.20) | Automated handling of alerts |
| Victim (10.2.0.0/16) | fw-victim | Firewall and IPsec tunnel |
| Victim | victim (10.2.2.10) | Monitored machine |
| Victim | attacker | Source of the attacks |

## Attack scenarios and results

| Scenario | MITRE ATT&CK | Wazuh rule | Result |
| --- | --- | --- | --- |
| SQL injection | T1190 | 31103 | Detected |
| Web page discovery | T1595.002 | 31151 | Detected |
| SSH brute force | T1110 | 5712 | Detected, attacker blocked for 5 minutes |
| Change to a monitored file | T1565.001 | 550 | Detected |
| New account | T1136 | 5902 | Detected |
| Port and service scan | T1046 | None | Missed: it needs a network sensor |

The file change and the new account are run from an administration session on the victim. They simulate an intruder who is already inside.

### Wazuh alerts

![Wazuh alerts raised by the attack scenarios](docs/images/wazuh-alerts.png)

### Shuffle runs

![Shuffle runs started by the Wazuh alerts](docs/images/shuffle-runs.png)

### Wazuh agent

![The monitored machine is active in Wazuh](docs/images/wazuh-agent.png)

The screenshots come from the first version of the lab, where some names are in French: `victime` is `victim`.

## Repository structure

```text
├── lab.sh        one entry point for every command
├── terraform/    network, machines and security groups
├── scripts/      firewalls, Wazuh, agent, Shuffle, attacks and checks
└── docs/         report and screenshots
```

## Before you start

1. **A computer with macOS or Linux.** On Windows, use [WSL](https://learn.microsoft.com/en-us/windows/wsl/install) with Ubuntu and run the commands in its terminal.
2. **[Terraform](https://developer.hashicorp.com/terraform/install)** 1.5 or newer.
3. **[AWS CLI](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)** version 2.
4. **AWS credentials** that can manage EC2 and VPC:
   - normal AWS account: run `aws configure`;
   - AWS Academy: open "AWS Details", then copy the "AWS CLI" block into `~/.aws/credentials`.
5. **About 3 GB of free disk space**, because Terraform downloads a large AWS provider.

An AWS account limited to the free plan may refuse the `t2.medium` machines. The region also needs 8 vCPUs, 3 Elastic IP addresses and 2 VPCs available.

## Run the project

```
git clone https://github.com/missaouiomar/aws-cloud-soc-lab.git
cd aws-cloud-soc-lab
bash lab.sh check
bash lab.sh all
```

The first command checks the tools and creates nothing. The second one shows the plan, asks you to answer `yes`, then works alone for about 25 minutes. Allow more time on a slow connection. The computer must stay on and connected.

If a step fails, fix the cause and run `bash lab.sh all` again. What is already done is kept.

## Expected result

At the end, the command shows the alerts it found, with their times:

```
OK       rule 31103   SQL injection
OK       rule 31151   web page discovery
OK       rule 100100  port scan, seen by Suricata
OK       rule 550     change to a monitored file
OK       rule 5902    new account
OK       rule 5712    SSH brute force
OK       rule 651     automatic block of the attacker
```

It also lists the runs received by Shuffle. The scan also causes a few web errors, which can add to those of the web attack and raise rule 31151 a second time.

## See the interfaces

```
bash lab.sh open
```

The command shows the passwords and stays open. In the meantime:

- Wazuh: https://localhost:8443 (self-signed certificate, so the browser warning is normal)
- Shuffle: http://localhost:3001 (workflow "Wazuh alerts")

To run the attacks again: `bash lab.sh demo`. After the SSH brute force, the attacker is blocked for 5 minutes, so wait until the block ends.

## Cost and deletion

The lab costs about $0.20 per hour, or $4 to $5 per day. This is an estimate for us-east-1, to be checked with the [AWS calculator](https://calculator.aws/). **It is billed as long as it exists.** To delete everything:

```
bash lab.sh destroy
```

Keep this folder until then: it contains the Terraform state, which is needed for the deletion. With AWS Academy, run this command before the session ends.

## Optional settings

Put them before the command, for example `REGION=eu-west-3 bash lab.sh all`:

| Setting | Default |
| --- | --- |
| `REGION` | `us-east-1` |
| `SMALL_TYPE` (firewalls, victim, attacker) | `t2.micro` |
| `WAZUH_TYPE` and `WAZUH_DISK` | `t2.medium` and `35` GB |
| `SHUFFLE_TYPE` | `t2.medium` |
| `NOTIFY_URL` (see below) | none |
| `ADMIN_CIDR` (address allowed for SSH) | your current public IP address |

If the account has no size limit, `WAZUH_TYPE=t2.large WAZUH_DISK=50` makes Wazuh faster.

### Receive a message for serious alerts

Set `NOTIFY_URL` to a Discord webhook, a Slack webhook or an [ntfy](https://ntfy.sh/) topic:

```
NOTIFY_URL=https://ntfy.sh/your-secret-topic bash lab.sh all
```

Shuffle then sends a message for each Wazuh alert of level 10 or higher: port scan, web page discovery and SSH brute force. A test message is sent during the installation. This address works like a password: anyone who has it can send messages, or read them on ntfy, so do not publish it.

## Troubleshooting

| Message | Solution |
| --- | --- |
| AWS credentials are missing or expired | Run `aws configure` again, or copy those of the Academy session again |
| "no space left on device" | Free about 3 GB on the disk, then run the same command again |
| `VcpuLimitExceeded` | Ask for more vCPUs in "Service Quotas", or change region |
| Cannot reach a machine | Your public IP address may have changed: `bash lab.sh deploy` |
| Another copy of this lab already exists | Delete it from the folder that created it, with `bash lab.sh destroy` or `terraform destroy` |
| An installation failed | Read the `install-*.log` file, then run `bash lab.sh install` |
| The lab disappeared after an Academy session | `bash lab.sh all` creates it again |

## What was tested

- **On AWS Academy, on December 24, 2026, from a Mac, with the default settings:**
  - `bash lab.sh all` created the 53 resources, installed everything and ran the attacks in less than 25 minutes. The six expected alerts were found and Shuffle received its runs.
  - `bash lab.sh destroy` deleted the 53 resources.
- **Changed between these two runs, in `lab.sh` only:** a warning when the disk is almost full, the full Terraform message if `terraform init` fails, the displayed durations, and a correction of the AWS account check, which refused `destroy` and a second `all` by mistake. The `all` command was run again after these changes only with a simulated AWS.
- **Not tested yet:** a normal AWS account, another region, and Windows with WSL.

## Security

- SSH is open only to the IP address of the person who runs the project.
- The SSH key, the tunnel key and the passwords are created during the installation. None of them is in this folder.
- The attacks only target the lab's `victim` machine.
- Afterwards, the `terraform` folder contains the state of the lab: do not publish it.

## Possible improvements

- **Filter the attacks:** route the attacker's traffic through `fw-victim`. Today both machines are in the same VPC, so the traffic goes directly to the victim.
- **Enrich the alerts in Shuffle:** look up the reputation of an address, or open a ticket.
- **Reduce the noise:** 103 of the 110 alerts of level 7 or higher came from the CIS configuration assessment. Harden the victim, or tune these rules.
- **Fix the tunnel for large packets:** fragmented packets do not pass. The Wazuh agent is not affected. A capture on both firewalls would help find the cause.
- **Enable vulnerability detection:** it is off because of the small Wazuh disk. `WAZUH_DISK=50` turns it on, if the AWS account accepts this size.
- **Protect the Terraform state:** store it in an encrypted S3 bucket with locking, instead of a local file.
- **Replace the self-signed certificate** of the Wazuh dashboard.

## License

[MIT](LICENSE)
