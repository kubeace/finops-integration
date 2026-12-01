# KubeAce FinOps: client integration scripts

Scripts that **KubeAce FinOps clients** run in their own cloud to connect it to
FinOps. They are public so that anyone can read exactly what they do before
running them.

Every script gives FinOps **read-only** access to cost and billing data only.
None of them creates keys or passwords, and none can change your workloads.

| Folder | What it is | How it's used |
|---|---|---|
| [`gcp/`](gcp/) | `connect.sh` shares your BigQuery billing export with your FinOps workspace's service account (BigQuery Data Viewer on that dataset only). `tutorial.md` is the step-by-step guide. | The **Open in Cloud Shell** button on the FinOps GCP card opens this folder in Google Cloud Shell, with the guide in the side panel. |

AWS and Azure need no script. FinOps opens AWS CloudFormation and the Azure
portal directly with a ready-made template.

## Run it yourself

In [Google Cloud Shell](https://shell.cloud.google.com):

```sh
git clone https://github.com/kubeace/finops-integration
cd finops-integration/gcp
bash connect.sh <FinOps service account from your GCP card>
```

## Remove access

* **GCP:** in BigQuery, open the billing export dataset, go to *Sharing →
  Permissions*, and remove the FinOps service account.

Questions: **info@kubeace.com**. Setup guide: https://finops.kubeace.com/docs
