// Lance le serveur de monde Godot headless depuis le dépôt (développement ; en production : unité systemd, voir docs/MULTIJOUEUR.md).
import { spawn } from 'node:child_process';
import { loadConfig } from '../src/config.js';

const cfg = loadConfig({ databaseUrl: process.env.DATABASE_URL || 'unused' });
const args = ['--headless', '--path', cfg.godot.project, '--script', 'res://tools/server.gd', '--', '--port', String(cfg.godot.port), '--seed', String(cfg.worldSeed)];
const child = spawn(cfg.godot.bin, args, { stdio: 'inherit' });
child.on('exit', (code) => process.exit(code ?? 0));
process.on('SIGTERM', () => child.kill('SIGTERM'));
process.on('SIGINT', () => child.kill('SIGINT'));
