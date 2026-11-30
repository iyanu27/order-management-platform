# GitHub Guide - Beginner Friendly

You said you are new to coding, so this guide assumes you have never pushed a project to GitHub.

## 1. Install Git

Check whether Git is installed:

```bash
git --version
```

If you see a version number, you are ready.

## 2. Create a GitHub account

Go to GitHub and sign in.

Create a NEW repository.

Recommended name:

`order-management-platform`

Choose:
- Public repository
- Do NOT add a README
- Do NOT add .gitignore
- Do NOT add a license

We already have these files locally.

## 3. Open the project folder

Open Terminal and move into the project:

```bash
cd order-management-platform
```

Check the files:

```bash
ls
```

You should see:

```text
backend
frontend
docker-compose.yml
README.md
GITHUB_GUIDE.md
```

## 4. Configure Git identity

Only needed once on your computer:

```bash
git config --global user.name "YOUR NAME"
git config --global user.email "YOUR GITHUB EMAIL"
```

## 5. Create the local Git repository

Run:

```bash
git init
```

This tells Git to start tracking this project.

## 6. Check what Git sees

```bash
git status
```

You should see files waiting to be added.

## 7. Add the files

```bash
git add .
```

The `.` means "add everything in this project folder except files excluded by .gitignore."

## 8. Create your first commit

```bash
git commit -m "feat: initial full-stack order management platform"
```

A commit is a saved checkpoint of your project.

## 9. Rename the branch to main

```bash
git branch -M main
```

## 10. Connect your local project to GitHub

On GitHub, open your new repository and copy the repository URL.

It will look similar to:

```text
https://github.com/YOUR_USERNAME/order-management-platform.git
```

Run:

```bash
git remote add origin https://github.com/YOUR_USERNAME/order-management-platform.git
```

Replace YOUR_USERNAME with your actual GitHub username.

## 11. Push the project

```bash
git push -u origin main
```

If GitHub asks you to authenticate, complete the browser/device authentication it provides.

## 12. Verify

Refresh your GitHub repository page.

You should now see:

```text
backend/
frontend/
docker-compose.yml
README.md
GITHUB_GUIDE.md
```

## 13. Your normal workflow after this

Whenever you change code:

```bash
git status
git add .
git commit -m "describe what you changed"
git push
```

For example:

```bash
git add .
git commit -m "feat: add order creation API"
git push
```

## 14. Recommended commit style

Use clear messages:

```text
feat: add product API
feat: add order dashboard
fix: correct database connection
docs: update deployment instructions
chore: update dependencies
ci: add GitHub Actions pipeline
```

## 15. Never commit these

Never push:

```text
.env
node_modules/
dist/
database passwords
AWS access keys
API keys
private certificates
SSH private keys
```

The project `.gitignore` already protects the common `.env`, `node_modules`, and build directories.

## 16. Before pushing any project

Run:

```bash
git status
```

Look carefully for secrets.

If you accidentally commit a password or API key, do not simply delete it in a later commit; the secret may remain in Git history. Rotate/revoke the exposed secret immediately.
