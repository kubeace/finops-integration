# Connect Google Cloud to KubeAce FinOps

<walkthrough-tutorial-duration duration="5"></walkthrough-tutorial-duration>

## Before you start

This guide gives KubeAce FinOps **read-only** access to your Google Cloud
billing export, and nothing else.

You need:

* **Billing Account Administrator** on the billing account you want to connect.
* **BigQuery Admin** (or Owner) on the project that holds, or will hold, the billing export.
* To have clicked **Connect** on the GCP card in FinOps (*Settings → Integrations*)
  in the last hour. That is what opened this page.

No key or password is created or shared. FinOps runs its queries in its own
project, so they are never billed to you.

Click **Start** to begin.

## Run the setup

<walkthrough-editor-open-file filePath="connect.sh">See what the script does</walkthrough-editor-open-file> (every command it runs is in that file).

Click the **Run in Cloud Shell** button on the command below (the icon at its
right), then press **Enter** in the terminal:

```sh
bash connect.sh
```

There is nothing to copy or paste. The script prints a link:

> **Click this link to connect this setup to FinOps**

**Click it.** It opens FinOps in your browser, where you're signed in. Check that
FinOps shows **the same code** as the terminal, click **Connect this setup to FinOps**,
then come back to this tab: the script carries on by itself. It then:

1. asks which **billing account** and **project** to use (if you have more than one);
2. finds your **detailed usage cost** export in BigQuery, or plans a dataset for it;
3. shows the **plan** and waits for your **yes**;
4. gives your FinOps workspace **BigQuery Data Viewer on that dataset only**;
5. tells FinOps where the export is, so the FinOps card **connects by itself**.

If Cloud Shell asks you to **Authorize**, click it: the script runs as you.

**Can't click the link?** Paste the **setup code** from your FinOps GCP card
(it looks like XXXX-XXXX-XXXX; not the code the terminal shows next to the link)
into the terminal and press Enter.

## Turn on the billing export (only if the script asked)

Skip this step if the script said it **found** your export table.

Otherwise the script printed a link. Google has no command for this one setting,
so it takes one click in the console:

1. Open the link the script printed (*Billing → Billing export*).
2. Under **Detailed usage cost**, click **Edit settings**.
3. Choose the **project** and **dataset** the script printed, then **Save**.

Google writes the first data within a few hours. FinOps shows "waiting for data"
until then; that is normal.

## Back to FinOps

Switch back to the FinOps tab. The GCP card has connected by itself: there are
no values to enter.

* If the export was already on, FinOps starts loading up to the last 12 months of costs.
* If you just turned the export on, the card says it is **waiting for data**
  until Google writes the first rows (usually a few hours).

## Done

<walkthrough-conclusion-trophy></walkthrough-conclusion-trophy>

FinOps can now read your billing export, and only that.

**To remove access later:** in BigQuery, open the dataset, go to *Sharing →
Permissions*, and remove the FinOps service account.

Questions? Email **info@kubeace.com**.
