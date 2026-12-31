// Version minimale du jeu. L'application envoie son numéro (nombre de commits, comme la passerelle) à chaque requête.
import { VERSION } from './version.js';

export const CLIENT_HEADER = 'X-Empire-Client';
/** « android/184 » ou « 184 ». Sans numéro : 0, donc trop ancienne dès qu'un minimum est fixé. */
export const buildOf = (value) => Number(/^(?:[a-z]+\/)?(\d{1,7})$/i.exec(String(value ?? ''))?.[1] ?? 0);
/** Le minimum ne dépasse jamais la version servie, même après un retour arrière du serveur : le client web a la même que lui. */
export const serverBuild = Number(VERSION.version.split('.')[2] ?? 0);
export const outdated = (world, build) => build < Math.min(serverBuild, world.content?.get('config|world')?.value?.min_client ?? 0);
