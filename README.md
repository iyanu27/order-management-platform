# Order Management Platform

A beginner-friendly full-stack application designed to become an SRE/DevOps portfolio project.

## Stack

- Frontend: React + TypeScript + Vite
- Backend: Node.js + TypeScript + Express
- Database: PostgreSQL
- ORM: Prisma
- Containerization: Docker
- Local orchestration: Docker Compose
- Future phases: Kubernetes, Kind, Helm, Terraform, ArgoCD, Argo Rollouts, Prometheus and Grafana

## Application architecture

Browser -> React frontend -> Node.js REST API -> PostgreSQL

## Run locally without Docker

### Backend

```bash
cd backend
npm install
cp .env.example .env
npx prisma generate
npx prisma migrate dev --name init
npm run dev
```

Backend: http://localhost:3000

### Frontend

Open another terminal:

```bash
cd frontend
npm install
npm run dev
```

Frontend: http://localhost:5173

## Run with Docker Compose

From the project root:

```bash
docker compose up --build
```

Open:

http://localhost:5173

The backend is available at:

http://localhost:3000/health

## GitHub

After testing locally:

```bash
git init
git add .
git commit -m "feat: initial full-stack order management platform"
git branch -M main
git remote add origin YOUR_GITHUB_REPOSITORY_URL
git push -u origin main
```

See GITHUB_GUIDE.md for the complete beginner-friendly GitHub walkthrough.

## Important

Do not commit `.env` files containing passwords or secrets. This project includes `.env.example` files instead.
