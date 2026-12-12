# Local Study Documents

Store your textbooks, lecture slides, cheat sheets, Kubernetes/OpenShift manifests, Jenkinsfiles, Ansible playbooks, Terraform configs, Python scripts, or Linux/VMware/PowerShell/Git/PKI notes here.

## How to Use Local Files with Open WebUI

1. **Persistent Knowledge Bases (Recommended for courses/textbooks):**
   - Open `http://127.0.0.1:3000`.
   - Go to **Workspace -> Knowledge** and click **+** to create a collection (for example: `Linux OS`, `Kubernetes`, `OpenShift`, `VMware`, `Jenkins`, `Python`, `PowerShell`, `Ansible`, `Terraform`, `Git`, or `Cryptography & PKI`).
   - Upload your PDFs, Markdown files, text notes, or code files from this folder.
   - In any chat, type `#` followed by the Knowledge collection name to query those documents using local RAG (`nomic-embed-text`).

2. **Quick Single-Chat Attachments:**
   - Click the **+** icon in the chat input bar (or drag and drop files directly into the chat) to ask questions about a specific file right away.

> This folder is also mounted read-only inside the `open-webui` container at `/documents`. Files placed here (except this `README.md`) are ignored by Git so your private notes stay local.
