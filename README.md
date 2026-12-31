# Ubuntu + SSH

最新版 Ubuntu（26.10）+ OpenSSH Server 的 Docker 配置，克隆后一条命令就能跑起来并 SSH 登录。
想要长期支持版，把 `Dockerfile` 第一行改成 `FROM ubuntu:26.04`（26.04 LTS）即可。

## 快速开始

```bash
git clone https://github.com/heudisi/ohmylkmkl.git
cd ohmylkmkl
cp .env.example .env
# 编辑 .env，把 SSH_PASSWORD 改成你自己的强密码
docker compose up -d --build
```

## SSH 登录信息

| 项目 | 值 |
|---|---|
| 主机 Host | 你运行 Docker 的机器 IP；本机运行填 `127.0.0.1` |
| 端口 Port | `2222` |
| 用户名 User | `ubuntu` |
| 密码 Password | 你在 `.env` 里设置的 `SSH_PASSWORD` |

```bash
ssh -p 2222 ubuntu@127.0.0.1
# 部署在服务器上时：
ssh -p 2222 ubuntu@你的服务器IP
```

## 说明

- 密码只通过 `.env` 注入，`.env` 已被 git 忽略，仓库里不存放任何真实密码。
- 也可以在 `.env` 里填 `SSH_PUBLIC_KEY`，用密钥登录。
- root 登录已禁用，`ubuntu` 用户带 sudo。
- 停止：`docker compose down`；连数据一起删：`docker compose down -v`。
- 公网部署时请改强密码、限制防火墙来源 IP，或改用密钥登录并关闭密码登录。
