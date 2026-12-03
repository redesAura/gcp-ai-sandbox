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

The spoke firewall blocks traffic from the sandbox block to other sandboxes and to the data subnet. Sandboxes still reach the platform subnet, because that's where the shared GPU cluster and the model endpoints live, and they still reach the Private Service Connect endpoints they use for Vector Search and model serving. Data only gets to sandboxes through Google APIs, never over the network. 5-sandboxes adds one allow rule per team so machines inside the same sandbox can talk to each other.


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


No Dataflow for anonymization

The PDF lists Dataflow next to Sensitive Data Protection. We don't need it. A scheduled DLP job reads new files in the raw bucket, masks personal data and writes the clean copy into the curated bucket by itself. Dataflow would add workers, a network and another key to manage for no gain. A second DLP job scans curated and saves anything it finds to BigQuery, and an empty table is how we prove no unmasked personal data got through.


Backups are versioning and soft delete, not copy jobs

The PDF wants datasets and models backed up with at most 24 hours of possible data loss. Buckets keep old versions and deleted files for a while, and BigQuery can restore tables from up to 7 days back. That already covers it, so there are no extra transfer jobs.


People who load raw data can't read it

Whoever writes into the raw zone gets a custom BigQuery role that can create and fill tables but not read them, and only upload rights on the raw bucket. The only thing that reads raw is the DLP service. That keeps the "sandboxes and people only see curated" rule true even for the people feeding the lake.


High-sensitivity data approval happens when access is granted

Datasets get a sensibilidad tag (baja, media, alta) from the org-level tag 1-org creates. The tag itself doesn't stop anyone. Today raw is alta and no sandbox can ever read it, and curated is baja. If some curated folder is ever classified as sensitive, it goes in sensitive_prefixes in policies/data.yaml, and from then on a team file that asks for it needs a data_approval value, which the policy check on the pull request enforces.


Workbench can't use Spot VMs

The PDF wants Spot for test Workbench instances, but the Workbench resource in the Google provider we use (6.50) has no Spot or scheduling setting at all. So Workbench cost is controlled by the automatic shutdown after 60 idle minutes and by the sandbox budget.


TPU boot disks use Google's encryption

The TPU VM resource has no setting for our own key on its boot disk. Training data and models live in buckets that do use our keys, so the TPU only has the OS and the runtime on a disk we can't control the key for.


GKE uses the compute key for disks and secrets

2-security doesn't create a separate key for GKE. The cluster uses the compute key both for node disks and for encrypting Kubernetes secrets. Adding a key just for GKE means changing 2-security, and nothing in the PDF asks for it.


Allowed models are listed one by one

The org policy that limits which Model Garden models can be used doesn't accept wildcards, so "gemini" can't just mean every Gemini model. Each family in allowed_models maps to a list of exact model IDs, and a new model version has to be added to that list by hand. That's actually in line with the PDF, which says adding a model needs a license and security review. The Vertex embedding models are allowed by default, otherwise the policy would also block the embeddings Vector Search needs.


Vector Search and the Feature Store can't use our own keys yet

This one is a real gap. The PDF wants our own keys on 100% of Vertex AI resources and also pins the Google provider to 6.x. In provider 6.50 (the last 6.x we use), Vector Search indexes, their endpoints and the Feature Store online store have no setting for a customer key, in either the regular or the beta provider. 1-org requires keys for Vertex AI in the ai-sandbox folder, so on a real deployment Google would most likely refuse to create them. The code is written and tested, but making it deployable needs one of two things: a newer provider that exposes the key setting, or an exception to the key policy for those resources. We can't confirm which without a real account.


Things Terraform can't create are documented, not faked

Training jobs, model deployments, Model Registry entries, pipeline runs and per-request safety settings are all runtime operations in Vertex AI, not Terraform resources. Vertex AI Agent Builder has no Terraform resource either. The modules build everything those need (buckets, keys, accounts, private endpoints, logging) and each module's README explains how a team does the runtime part. Agents run on a private Cloud Run service that can only call the internal services listed as approved.


Endpoints don't scale to zero from Terraform

The PDF wants endpoints to scale to zero outside working hours. That's set when a model is deployed, not when the endpoint is created, so it lives in the endpoints module README as a deployment step. The budget shutdown in sprint 5 also undeploys models when a sandbox runs out of money.


Prompt logs expire by partition

The prompt and response log table is split by day and each day is deleted after 90 days. Expiring the whole table instead would delete every log at once when the table turns 90 days old.


The Feature Store is reachable only through Private Service Connect

It's the same rule as everything else in the sandbox: no public endpoints. It also can't use our own key, see the Vector Search entry above.


The allowed models policy lives in 1-org

The vertex-models module was first used from stage 4. That would have needed the stage 4 pipeline account to be an org policy admin, a role Google only grants for the whole organization, which would also let it change the key policies 1-org sets. So 1-org, which already owns every org policy, calls the module with the allowed_models list. Stage 4 only gets permission to manage the Model Armor floor setting on the ai-sandbox folder.


Each AI project only gets key access for the services it uses

2-security used to grant every service's agent on every AI project. Agents of services that aren't enabled don't exist, and Google refuses permissions for accounts that don't exist, so the second pass of 2-security would have failed. Now stage 4 works out which services each project really enables and passes that list along, and 2-security only grants those.


The GPU cluster is reached through its DNS endpoint

The cluster's control plane has no public IP and no bastion. To run anything on it (like the nvidia-smi job that proves the "first job on GPU" milestone) people use the cluster's DNS endpoint, which goes through Google's API and checks IAM, so it works inside VPC Service Controls. Only the groups in grupos_gke get developer access. stages/4-ai-platform/k8s has the test job and a storage class that uses our own key, because the default one would be blocked by the key policy.


The raw zone is a bucket only

There was also a raw BigQuery dataset, but the DLP job only anonymizes files in the raw bucket, so nothing would ever have cleaned what landed in raw BigQuery. Raw data now only lands in the bucket. The curated BigQuery dataset is loaded from the anonymized curated bucket.


One topic and one function stop everything

Budget alerts and the idle GPU alert both go to the same Pub/Sub topic in ai-platform, and one Cloud Run function reads both. The function tells them apart by the shape of the message. Below 100% of the budget it does nothing. At 100% it stops GPU machines and Workbench instances, scales GPU node pools to zero and takes models off endpoints in that sandbox. For an idle GPU alert it stops just that machine. It only touches things that are still running, so getting the same alert twice is harmless.


Budget names end with the project ID

Google's budget alerts don't say which project they're about. The budget's display name always ends with the sandbox project ID, and that's how the function knows where to act. The budget submodule refuses names that don't follow that rule.


Workbench stops at 100% even without a GPU

The PDF says GPUs, Workbench and endpoints stop when the budget runs out, so every Workbench instance in the sandbox stops, not only the ones with GPUs. Plain machines are only stopped if they have a GPU.


GPU quotas cover Spot too

Google counts Spot GPUs separately from regular ones. If only the regular quota were set, a team could still start as many Spot GPUs as the default allows. So a quota of 4 L4s in the team file means 4 regular and 4 Spot.


The availability target is measured all day on the Vertex AI API

The PDF asks for 99.5% monthly during working hours for the shared platform. Cloud Monitoring can't limit a target to working hours, so it's measured around the clock, which is stricter. It's based on errors of the Vertex AI API, the part every team depends on.


Nothing that needs Google Cloud runs until it's turned on

The pipeline already has plan with cost estimate, apply after merge, daily drift checks and deletion of expired sandboxes, but those jobs only run when the repository variable GCP_HABILITADO is true (and Infracost also needs its API key). Today, without an account, every pull request still runs fmt, validate, tests, tflint, checkov, the Python tests of the shutdown function and the policy checks on team files. The expiry notices also run, since they only read the team files.


An expired sandbox doesn't block other pull requests

The policy that rejects past expiry dates only looks at team files changed in the pull request. Otherwise a sandbox that already expired and is waiting for its deletion pull request would make every other pull request fail.


The pipeline never applies 0-bootstrap

0-bootstrap creates the pipeline's own accounts and state bucket, so it has to be applied by hand once. The pipeline applies 1-org to 5-sandboxes in order, only for stages whose files or modules changed.


Team sandboxes live in their own subfolder

Sandbox projects go in ai-sandbox/equipos instead of directly in ai-sandbox. The sandbox pipeline can only create and delete projects in that subfolder, so it can never delete ai-platform or ai-data. The budget shutdown function also only has its stop permissions there. Org policies and the firewall are inherited from ai-sandbox, so nothing else changes.


The sandbox pipeline can hand out a few specific roles, nothing else

A sandbox has to be created from one team file, so 5-sandboxes has to grant some access on shared things it doesn't own: the network a team's subnet lives in, the encryption keys, the shared image repositories, the curated bucket, the budget topic and the GPU cluster. Instead of admin roles on those, it gets small custom roles that can only read and set the IAM policy of that one resource, plus a condition saying which role it's allowed to grant there (networkUser on sandbox subnets, encrypter/decrypter on sandbox keys, reader on repositories, objectViewer on the curated bucket, publisher on the budget topic, cluster viewer on the shared GKE project). Two caveats we couldn't confirm without an account. First, the "which role it can grant" condition is documented for projects; on buckets, keys, topics, repositories and subnets Google might reject it or might not enforce it, in which case the per-resource scoping is the only limit. Second, the Shared VPC admin role 5-sandboxes needs at the org level very likely already lets it set IAM on any subnet; fully closing that would take an IAM deny policy.


1-org runs a second time too

The budget shutdown function's account is created in stage 4, but the permissions to stop things in team sandboxes are granted at the folder level, which only 1-org can do. So after stage 4, 1-org is applied again with that account, the same way 2-security is.


The budget shutdown function only touches sandboxes

Even with permissions only on the equipos folder, the function also refuses any project whose ID doesn't start with the sandbox prefix (<prefijo>-aisbx-). Anyone who can publish to the budget topic could otherwise send a fake "budget exhausted" message naming a project and get it shut down.


Pull requests plan with read-only accounts

Code in a pull request hasn't been reviewed yet, so it never runs with the accounts that change things. 0-bootstrap creates a read-only plan account per stage, which pull requests use (with no state lock, since they can't write the state). The accounts that apply changes can only be used from the main branch, which Workload Identity Federation checks. All third-party GitHub Actions are pinned to an exact commit, and Dependabot proposes updates.


Prompt logs go away with their sandbox

Each sandbox keeps its prompt and response logs for 90 days in its own dataset. When a sandbox expires and its project is deleted, those logs are deleted with it. The audit trail that matters (who did what, and data access on sensitive services) is in the organization log bucket for 400 days regardless, and teams get warnings 14 and 3 days before expiry if they want to export anything.


GCP credentials only go to jobs in protected GitHub environments

A pull request can edit the workflow files, so tying accounts to branches or to a specific workflow isn't enough. Workload Identity Federation only hands an account to a job running in a GitHub environment: each stage's apply account to the environment named after that stage (main branch only, with approvers), the read-only plan accounts to the plan environment (a maintainer approves before a pull request's code gets credentials) and to the drift environment (main branch only). GitHub enforces environment rules even if a pull request edits the workflows. For apply and drift, Workload Identity Federation also checks the branch is main, because GitHub creates a missing environment on the fly with no protection, and a pull request job never runs on main. The plan environment can't be tied to a branch, so it has to exist with approvers before GCP_HABILITADO is turned on. Every job that talks to Google Cloud runs in an environment; one without an environment can't get credentials at all. Once approved, a plan can still read the Terraform state of every stage, including the VPN key when the VPN is on, so approvers should look at what a pull request runs before approving the plan. The plan accounts also get through the VPC Service Controls perimeter from anywhere and for every service, like the apply accounts: GitHub's runners have no fixed IPs to build an access level from, and our perimeter module can't filter by API method. Their org-level Viewer role can read some data (BigQuery tables, for example), not just configuration, so the approval step is what stands between an unreviewed pull request and that data. The way to tighten it after the first deployment is replacing Viewer with the specific metadata viewer roles each stage's plan really needs.


Prompt log retention depends on how Vertex AI creates its table

Vertex AI insists on creating the request and response log table itself, so we can't create it with a 90-day setting. The log datasets delete each day's data after 90 days, which works if Vertex creates the table split by day on logging_time. We couldn't confirm that without an account. Expiring the whole table after 90 days instead would delete recent logs too and likely break logging. So the first real deployment has to check the created table: if it isn't split by day, add a scheduled query that deletes rows older than 90 days.


The allowed model list needs a review every quarter

Google retires model versions on fixed dates: every Gemini 2.x version in the first list was retired on October 20, 2026, which would have blocked every Gemini call. The list now uses the current versions (gemini-3.8-flash, gemini-3.5-flash, gemini-3.5-flash-lite, gemini-3.1-flash-lite, plus the embedding models). Someone on the platform team has to check Google's model versions page every quarter and update it, otherwise teams lose access to Gemini when the next retirement date passes.


Vector Search indexes are created through the API, not Terraform

Because the Terraform provider can't set our key on Vector Search, 5-sandboxes doesn't create indexes. A team that lists vector-search gets the permissions, and creates its index and private endpoint with our key through the Vertex AI REST API (encryptionSpec), as the 5-sandboxes and vector-search READMEs show. The module stays in the repo for when the provider supports the key. The Feature Store has the same problem, so it's off by default.


The very first deployment isn't a single pipeline run

One of the PDF's goals is deploying the whole platform from scratch with one pipeline and no manual steps outside bootstrap. We don't fully meet it. The keys in 2-security can only be granted to service agents that already exist, so the first time around 4-ai-platform has to create its projects first (-target), then 2-security and 1-org run a second time with stage 4's outputs, and the tfvars variables in GitHub have to be updated between those passes. The apply workflow runs each stage once in order, which is enough for every change after the first deployment, but not for the first one. docs/despliegue.md walks through that first deployment by hand.


The shared GPU cluster isn't shut down by any team's budget

The budget shutdown acts on team sandboxes. The GKE cluster with GPU pools lives in ai-platform and is shared, so no single team's budget owns it. Its GPU pools scale to zero on their own when no pods ask for GPUs, and its cost shows up in the platform's own spending, not in a team's budget.


Budgets are in the billing account's currency

The team file field is called monthly_budget_usd because that's what the PDF calls it, but Google creates budgets in whatever currency the billing account uses. If the account is in pesos, the number is pesos.


At 100% the shutdown also covers TPUs and running training jobs

Besides GPU machines, Workbench, GKE GPU pools and endpoints, the function stops TPU VMs and cancels Vertex AI custom training, tuning and pipeline jobs that are still running in the sandbox. Otherwise a fine-tuning job on an A100 would keep spending after the budget is gone.


The logging project is inside the perimeter

The per-team cost view in ai-platform reads the billing export in the logging project, and a query from inside the perimeter to a project outside it is blocked. So the logging project joins the perimeter, with ingress rules for the organization's audit log sink. Two things we couldn't confirm without an account: that Cloud Billing can write its export into a dataset inside a perimeter, and the exact identity the audit sink writes with. If either fails on the first deployment, those are the rules to adjust.


The first real deployment runs on a free-trial account

The project finally got a Google Cloud account for the delivery week: a personal free trial (about US$300 of credit, billed in Mexican pesos) with its own organization. A free trial never charges the card, which is the point, but it has hard limits that the design runs into: no GPUs or TPUs and no quota requests, at most 8 vCPUs running at once, and at most five projects linked to the billing account. Every change made for it is a variable whose default keeps the original design, and the free-trial values live in each stage's terraform.tfvars (not in the repo). GKE is zonal with one e2-standard-2 node (zona_gke, pool_sistema_gke), so the cluster fee falls in GKE's free tier; Workbench uses e2-standard-2 with a 20 GB data disk (maquina_workbench, disco_datos_workbench_gb); and sandboxes don't ask for GPU quota (solicitar_cuotas_gpu = false). The GPU pool is still defined with a minimum of zero, it just can't get nodes. Everything is torn down on December 5, two days after the delivery.


The free-trial deployment fits in five projects

The design needs eight projects (seed, net-hub, logging, security, ai-platform, ai-data and one per team) and the free trial links five. Asking Google for more takes days and can be refused on a trial, so the deployment folds two pairs together: 1-org puts the audit log bucket and the billing dataset in security (proyecto_logging_separado = false) and 4-ai-platform puts the data lake and DLP in ai-platform (proyecto_datos_separado = false). Outputs keep their keys (proyectos["logging"] points at security) so the stages after them don't change, and 2-security aims the audit sink ingress rule at security with numero_proyecto_logging. Only one sandbox fits, so riesgos moved to teams/inactivos/, which 5-sandboxes doesn't read, and analitica also asks for agents so one sandbox covers every service. The cost is weaker separation: whoever administers security also administers the audit logs, and the raw data lives next to the platform. IAM on the buckets and datasets still keeps raw readable only by DLP.


Organizations without Cloud Identity use user members

The organization was created from a Gmail account, so it has no Cloud Identity directory: no groups and no customer ID. Every function in 1-org's grupos takes a user: member (all of them the same person here), and each role is granted once even when several functions point at the same member. 5-sandboxes has miembro_unico_equipos, which replaces owner_group and every group in the team files, so the public YAML files keep their placeholder addresses. The domain restriction (iam.allowedPolicyMemberDomains) needs a Cloud Identity customer ID, so it stays off (issue #18).


New organizations come with default policies

Organizations created since 2024 get Google's secure-by-default organization policies, and six of them are constraints 1-org also sets (service account keys, uniform bucket access, protocol forwarding and others). Creating them fails with "already exists", so the first deployment imported them into 1-org's state. Before a terraform destroy of 1-org, remove those six from the state (terraform state rm) so the organization keeps Google's defaults.


Some APIs bill stage-account calls to the seed

The stages run as service accounts that live in the seed, and some APIs (BigQuery first) bill the call to the account's own project instead of the resource's project, failing with "API not enabled" on the seed. 0-bootstrap now also enables BigQuery, Pub/Sub, Monitoring, DNS, Secret Manager and DLP on the seed.


Billing roles go on the billing account when it's outside the organization

The free-trial billing account doesn't belong to the organization, so billing.user at the organization level reaches nothing. With facturacion_en_organizacion = false, 0-bootstrap grants the billing roles of the stage accounts directly on the billing account, and also lets the plan accounts of 4-ai-platform and 5-sandboxes read budgets, which they need to refresh the budgets in a plan.


Network Connectivity Center is the biggest fixed cost

With GKE in the free tier, the two NCC VPC spokes are the largest always-on charge: US$0.10 per hour each, about US$4.80 a day. They stay because hub-and-spoke is part of the design, even though without the VPN they don't carry traffic yet.


Topics and repositories can't carry IAM conditions

The first real apply confirmed one of the caveats above: Pub/Sub topics and Artifact Registry repositories refuse IAM conditions ("Can't set conditional policy on this resource"). On those, sa-5-sandboxes keeps the custom role that only reads and sets the IAM policy of that one topic or repository, without the "which role it can grant" condition. Buckets and KMS keys accepted the condition, so they keep it.


Model Armor's Vertex AI integration is per project

Google only lets a Model Armor floor setting connect to Vertex AI (integrated_services) at project level; on a folder it fails with "Integrated services can't be updated at folder/org level floor settings". The ai-sandbox folder keeps a floor setting with the minimum filters, and the new submodule modules/ai-guardrails/piso gives ai-platform and every sandbox their own floor setting connected to Vertex AI, with the same filters.


Attributes Google fills in are ignored

Two resources showed a diff on every plan after the first apply, which would break the "second plan shows zero changes" criterion. The GKE cluster, created without its default pool, reads back one pool's node_config (spot = true from the GPU pool) and Terraform wanted to rebuild the cluster; the cluster now ignores node_config, since the pools are managed as their own resources. BigQuery datasets read back the sensibilidad tag that a separate tag binding attaches, so the data lake datasets ignore resource_tags.


Private values never reach public pipeline output

The repository is public, so Actions logs and job summaries are public too, and the tfvars carry the administrator's e-mail and the organization and billing IDs. The VALORES_PRIVADOS secret lists those values one per line: the stage workflow masks them in the log and replaces them with *** in the plan summary before writing it. Infracost comments and drift issues only carry resource addresses and costs.


More attributes Google fills in

Two more resources showed a diff right after being created. Workbench adds three metadata keys of its own (enable-antigravity, enable-jupyterlab4, new-proxy-agent-enabled); the module now declares them, so the idle timeout stays managed by Terraform and a new key Google adds later shows up in the daily drift check. Cloud Run returns a service-level scaling block with zero instances; the agent service ignores it, since the scaling that matters is the template's 0 to max_instancias.


The sandbox pipeline reads the shared Docker repository

Creating a team's agent service failed because Cloud Run checks that whoever deploys can download the image, not only the Cloud Run agent that runs it. 4-ai-platform gives sa-5-sandboxes Artifact Registry reader on the shared Docker repository.


The perimeter is enforced with the Tec network as access level

The dry-run logs showed three more things an enforced perimeter would break, all fixed before enforcing: the cost-guard function calls the sandbox APIs from outside the perimeter network (new cuentas_cost_guard ingress rule, without it the budget shutdown would stop nothing), and Workbench's agent uses agentcommunication.googleapis.com from the VPC (now an accessible service). The access level is the Tec network (131.178.0.0/16), where the platform is administered and presented; campus egress IPs change between sessions, so a single address would lock the administrator out. Another network is one more entry in rangos_ip_corporativos. The pipeline and stage accounts already enter from anywhere by identity.


Billing export works inside the perimeter, queries need an explicit key

The open question about the logging project is settled: Cloud Billing writes its export into the dataset inside the enforced perimeter without any ingress rule, so identidades_facturacion stays empty. Two things came up creating the cost view. Its dataset_facturacion input still pointed at the old logging project after the consolidation, and VPC-SC blocked the view as an egress to a project outside the perimeter; inputs that come from another stage's outputs have to be refreshed after a change like that. And restrictNonCmekServices on BigQuery wants every query in ai-sandbox to name its key for the results table: setting a default key on the project doesn't satisfy it, so people pick the bigquery key in the query settings.
