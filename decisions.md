Decisions

The challenge PDF contradicts itself in a few places and leaves other things open. This file says what we picked and why, so nobody has to guess later.


Stages pass values to each other through variables

Every stage gets what it needs from earlier stages as input variables, and each one has a terraform.tfvars.example that says which output each value comes from. Google's template reads other stages' state directly with terraform_remote_state, but that's a pain to test with mock providers and it ties every stage to the exact output names of the others. 1-org and 2-security already worked this way, so networks and everything after follows the same rule. The full list of inputs and outputs is in docs/contratos-entre-etapas.md.


Both VPCs live in the net-hub project

The PDF wants a hub-and-spoke Shared VPC but only lists three projects in the common folder: net-hub, logging and security. The ai-platform project could host the spoke, but it's created in stage 4, after networks. So net-hub hosts both the hub VPC (on-prem connectivity and DNS) and the spoke VPC where AI workloads run, which also gets Cloud NAT since that's where the traffic starts. They're still two separate networks joined through Network Connectivity Center, and every project in ai-sandbox attaches to net-hub as a Shared VPC service project.


Networks got rewritten

stages/3-networks was still Google's template with some changes on top. It couldn't even run terraform init, it read values that 1-org never produces (interconnect projects, a network folder, dev/nonprod/prod Shared VPC projects), and this project doesn't have environments at all. Fixing that meant rewriting it. The IP plan in docs/plan-ip.md and the VPN settings (two tunnels in us-central1, ASNs, BGP ranges) were kept as they were.


Internet egress is filtered by the firewall, not by Cloud NAT

The PDF says internet egress goes through Cloud NAT with a list of allowed domains. Cloud NAT can't filter by domain. The hierarchical firewall policy on the ai-sandbox folder (in 2-security) already has an FQDN rule that only allows HTTPS to package and model repositories, and Cloud NAT just provides the exit.


Sandbox subnets are created by 5-sandboxes

Each team gets a /22 carved out of a reserved block in the spoke VPC. The team file says which slot with subnet_index. If the slot came from sorting team names instead, adding a new team would shift every other team's subnet and Terraform would destroy them. Doing it in 5-sandboxes means a new sandbox only needs one YAML file, like the PDF asks.


The team file format

It's the example from the PDF plus a few fields we needed: subnet_index for the network slot, accelerator_approval for H100 and TPU requests (the PDF says those need a request), and groups for the data scientist, ML engineer and reviewer groups. The format is in docs/contratos-entre-etapas.md.


The budget is required in the team file

The PDF says the pipeline rejects sandboxes without a budget, but it also lists a default_sandbox_budget_usd variable of 2000. The policy check wins, so monthly_budget_usd has to be in the file. The Terraform variable stays only as a fallback so a plan never breaks if someone skips the check.


The Private Service Connect endpoint for Google APIs is in the spoke

The plan was one endpoint in the hub, shared with the spoke through Network Connectivity Center. Sharing endpoints for global Google APIs that way is still a preview feature that Terraform's provider doesn't support yet, so the endpoint (10.255.255.10, pointed at the VPC Service Controls bundle) lives in the spoke, next to the workloads. The hub and on-prem can't reach it, so they get their own copy of the googleapis.com DNS zones that points to the restricted.googleapis.com range instead.


Sandboxes can't reach each other or the data subnet

The spoke firewall blocks traffic from the sandbox block to other sandboxes and to the data subnet. Sandboxes still reach the platform subnet, because that's where the shared GPU cluster and the model endpoints live, and they still reach Private Service Access for Vector Search. Data only gets to sandboxes through Google APIs, never over the network. 5-sandboxes adds one allow rule per team so machines inside the same sandbox can talk to each other.


On-prem doesn't get routes to the sandboxes

The VPN tells on-prem about the platform and data subnets and Google's API ranges, but not about the sandbox block. On-prem data sources are something the platform pulls from, and nobody on-prem needs to open connections into a team's sandbox.


The VPN key ends up in Terraform state

The tunnels read the pre-shared key from Secret Manager, and Terraform stores it in state. Terraform 1.9 doesn't have ephemeral values, which is what would avoid that. The state bucket is private and encrypted with our own key, so we're living with it. The VPN stays off until we know the on-prem gateway IPs anyway.


Pipeline accounts only get org-wide roles when they really need them

0-bootstrap gives each stage's service account its roles across the whole organization. That's fine for things that only exist at that level (folders, org policies, Shared VPC admin), but most roles only matter in one project. Those get granted on that project by the stage that creates it instead. For example, 1-org creates net-hub, so 1-org gives sa-3-networks its DNS, Network Connectivity Center and Service Networking roles on net-hub only. Later stages follow the same rule.


The sandbox firewall is attached to the common folder too

The firewall policy that only lets sandboxes reach approved package and model sites was first attached only to the ai-sandbox folder. That never applied to anything: sandbox machines use networks owned by net-hub, and with Shared VPC Google applies the folder policies of the project that owns the network, which is net-hub in the common folder. So the policy now lives at the organization level and is attached to both folders. The hub VPC has no machines, and the traffic it does carry (VPN and DNS to on-prem) uses internal ranges that the policy hands over to the VPC firewall.


Detailed audit logs only for services that hold sensitive data

Admin activity is logged for every service. Data reads and writes are only logged for Vertex AI, BigQuery, Cloud Storage, KMS and Secret Manager. Logging every read of every service across the whole org would make logs one of the biggest costs of the platform, and the PDF says cost is the main risk.


Billing account permissions assume the billing account belongs to the organization

0-bootstrap gives the pipeline accounts billing.user at the organization level. That only works if the billing account is owned by the organization. If it isn't, that role has to be granted directly on the billing account instead.
