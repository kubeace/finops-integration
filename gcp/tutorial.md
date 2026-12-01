# Connect Google Cloud to KubeAce FinOps

<walkthrough-tutorial-duration duration="5"></walkthrough-tutorial-duration>

## Before you start

This guide gives KubeAce FinOps **read-only** access to your Google Cloud
billing export, and nothing else.

You need:

* **Billing Account Administrator** on the billing account you want to connect.
* **BigQuery Admin** (or Owner) on the project that holds, or will hold, the billing export.
* Your **FinOps service account**. It is shown on the GCP card in FinOps
  (*Settings → Integrations*) and ends in `.iam.gserviceaccount.com`.

No key or password is created or shared. FinOps runs its queries in its own
project, so they are never billed to you.

Click **Start** to begin.

## Run the setup script

<walkthrough-editor-open-file filePath="connect.sh">See what the script does</walkthrough-editor-open-file> (every command it runs is in that file).

In FinOps, click **Copy** next to the command on the GCP card, paste it into the
terminal below and press Enter. It looks like this:

```sh
bash connect.sh fo-xxxxxxxxxxxxxxxxxxxx@finops-project.iam.gserviceaccount.com
```

Or run it without the service account, and paste it when asked:

```sh
bash connect.sh
```

The script will:

1. ask which **billing account** and **project** to use (if you have more than one);
2. find your **detailed usage cost** export in BigQuery, or create a dataset for it;
3. give the FinOps service account **BigQuery Data Viewer on that dataset only**;
4. print the three values for FinOps.

If Cloud Shell asks you to **Authorize**, click it: the script runs as you.

## Turn on the billing export (only if the script asked)

Skip this step if the script said it **found** your export table.

Otherwise the script printed a link. Google has no command for this one setting,
so it takes one click in the console:

1. Open the link the script printed (*Billing → Billing export*).
2. Under **Detailed usage cost**, click **Edit settings**.
3. Choose the **project** and **dataset** the script printed, then **Save**.

Google writes the first data within a few hours. FinOps shows "waiting for data"
until then; that is normal.

## Paste the values into FinOps

Back in FinOps, on the GCP card, paste the three values the script printed:

* **Billing account ID**
* **Project ID**
* **Dataset ID**

Then click **Connect**. FinOps checks the access and shows the result on the card.
The first sync loads up to the last 12 months of costs.

## Done

<walkthrough-conclusion-trophy></walkthrough-conclusion-trophy>

FinOps can now read your billing export, and only that.

**To remove access later:** in BigQuery, open the dataset, go to *Sharing →
Permissions*, and remove the FinOps service account.

Questions? Email **info@kubeace.com**.
