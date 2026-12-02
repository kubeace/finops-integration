# KubeAce FinOps: client integration scripts

Scripts that **KubeAce FinOps clients** run in their own cloud to connect it to
FinOps. They are public so that anyone can read exactly what they do before
running them.

Every script gives FinOps **read-only** access to cost and billing data only.
None of them creates keys or passwords, and none can change your workloads.

| Folder | What it is | How it's used |
|---|---|---|
| [`gcp/`](gcp/) | `connect.sh` shows a plan, then shares your BigQuery billing export with your FinOps workspace's service account (BigQuery Data Viewer on that dataset only) and tells FinOps where it is. `tutorial.md` is the step-by-step guide. | **Connect** on the FinOps GCP card opens this folder in Google Cloud Shell, with the guide in the side panel. |

AWS and Azure need no script. FinOps opens AWS CloudFormation and the Azure
portal directly with a ready-made template.

## Run it yourself

In [Google Cloud Shell](https://shell.cloud.google.com):

```sh
git clone https://github.com/kubeace/finops-integration
cd finops-integration/gcp
bash connect.sh
```

The script prints a link: click it, check that FinOps shows the same code as the terminal, and
click **Connect this setup to FinOps**. If you can't click the link, run `bash connect.sh <code>` with the
code shown on the FinOps GCP card instead.

## Remove access

* **GCP:** in BigQuery, open the billing export dataset, go to *Sharing →
  Permissions*, and remove the FinOps service account.

Questions: **info@kubeace.com**. Setup guide: https://finops.kubeace.com/docs
