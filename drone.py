import argparse
import re
import socket
import threading
import time
from pathlib import Path

import pygame
from pyswip import Prolog
# STALE_HOST = "192.168.1.3"
HOST, PORT = "139.82.3.102", 8888
NOME = "Little Priest"
COR = (0, 200, 255)
TICK = 0.01
ESCALA, LARG, ALT = 16, 59, 34
COMANDO = {"andar": "w", "andar_re": "s", "virar_esquerda": "a",
           "virar_direita": "d", "pegar": "t", "atacar": "e"}

AREIA = (200, 180, 130)
CORES = {"v": AREIA, "o": AREIA, "u": AREIA,
         "s": (60, 110, 60),
         "p": (110, 50, 50), "P": (0, 0, 0),
         "t": (90, 60, 120), "T": (170, 60, 230),
         "#": (120, 120, 120)}
ITENS = {"o": (240, 200, 40), "u": (230, 50, 50)}
DELTA = {"north": (0, -1), "south": (0, 1), "east": (1, 0), "west": (-1, 0)}


def atomo(s):
    """Texto do servidor vira atomo Prolog (minusculo, sem aspas: nada injeta codigo na consulta)."""
    return "'" + re.sub(r"[^\w#]", "", s.lower()) + "'"


class Servidor:
    """Protocolo do devkit: linhas terminadas em \\n, campos separados por ';'."""

    def __init__(self):
        self.sock = socket.create_connection((HOST, PORT))
        self.lock = threading.Lock()
        self.jogo, self.tempo = "", 0
        self.status = None
        self.obs = None
        self.eventos = set()
        self.pendentes, self.ultima_obs = 0, time.time()
        threading.Thread(target=self.ler, daemon=True).start()

    def envia(self, *cmds):
        with self.lock:
            self.pendentes += cmds.count("o")
        self.sock.sendall("".join(c + "\n" for c in cmds).encode())

    def ler(self):
        buf = ""
        while dados := self.sock.recv(4096):
            buf += dados.decode("utf-8", "replace")
            *linhas, buf = buf.split("\n")
            for linha in linhas:
                self.trata(linha.strip().split(";"))
        print("Desconectado do servidor")

    def trata(self, c):
        with self.lock:
            if c[0] == "g" and len(c) == 3:
                self.jogo, self.tempo = c[1], int(c[2])
            elif c[0] == "s" and len(c) == 7:
                self.status = (int(c[1]), int(c[2]), c[3].lower(), c[4], int(c[5]), int(c[6]))
            elif c[0] == "o":
                self.pendentes, self.ultima_obs = max(0, self.pendentes - 1), time.time()
                if self.pendentes == 0:  # so vale a resposta do ultimo pedido: uma atrasada repetiria o movimento
                    self.obs = [o.strip() for o in ",".join(c[1:]).split(",") if o.strip()]
            elif c[0] in ("h", "d") and len(c) > 1:
                self.eventos.add("hit" if c[0] == "h" else "damage")
                print("[combate]", f"acertei {c[1]}" if c[0] == "h" else f"{c[1]} me acertou")
            elif c[0] == "notification" and len(c) > 1:
                print("[servidor]", c[1])


class Agente:
    def __init__(self):
        self.pl = Prolog()
        self.pl.consult(str(Path(__file__).with_name("agente.pl")).replace("\\", "/"))
        self.mapa = ""

    def q(self, consulta):
        return list(self.pl.query(consulta))

    def decide(self, x, y, d, energia, obs):
        r = self.q(f"executa_acao({x},{y},{atomo(d)},{energia},[{','.join(map(atomo, obs))}],A)")
        return str(r[0]["A"]) if r else "nada"

    def atualiza_mapa(self):
        self.mapa = str(self.q("mapa(S)")[0]["S"])


def desenha(tela, fonte, agente, status, tempo, acao):
    e = ESCALA
    tela.fill((40, 40, 40))
    for i, c in enumerate(agente.mapa):
        x, y = i % LARG, i // LARG
        if c in CORES:
            pygame.draw.rect(tela, CORES[c], (x * e, y * e, e - 1, e - 1))
        if c in ITENS:
            pygame.draw.circle(tela, ITENS[c], (x * e + e // 2, y * e + e // 2), e // 3)
    if status:
        x, y, d, estado, pontos, energia = status
        dx, dy = DELTA.get(d, (0, -1))
        cx, cy, r = x * e + e / 2, y * e + e / 2, e / 2 - 1
        ponta = [(cx + dx * r, cy + dy * r), (cx - dx * r - dy * r, cy - dy * r + dx * r),
                 (cx - dx * r + dy * r, cy - dy * r - dx * r)]
        pygame.draw.polygon(tela, (0, 200, 255) if estado == "game" else (150, 150, 150), ponta)
        texto = f"{tempo}s   Pontos: {pontos}   Energia: {energia}   Estado: {estado}   Acao: {acao}"
        tela.blit(fonte.render(texto, True, (255, 255, 255)), (8, ALT * e + 8))


def main():
    args = argparse.ArgumentParser(description="Drone logico do Desafio dos Drones (INF1771)")
    args.add_argument("--mapa", action="store_true", help="abre a janela com o mapa conhecido pelo agente")
    mapa = args.parse_args().mapa

    srv = Servidor()
    srv.envia("name;" + NOME, "color;%d;%d;%d" % COR)
    agente = Agente()

    if mapa:
        pygame.init()
        pygame.display.set_caption("INF1771 Desafio dos Drones - Agente Logico")
        tela = pygame.display.set_mode((LARG * ESCALA, ALT * ESCALA + 30))
        fonte = pygame.font.Font(None, 22)
        relogio = pygame.time.Clock()
    jogo_ant, estado_ant, acao, pedido = "", "", "", 0.0

    try:
        while not (mapa and any(ev.type == pygame.QUIT for ev in pygame.event.get())):
            srv.envia("g")
            with srv.lock:
                jogo, status, obs = srv.jogo, srv.status, srv.obs
                if obs is not None:
                    srv.obs = None
                    obs += sorted(srv.eventos)
                    srv.eventos.clear()

            if jogo != jogo_ant:
                print("Status do jogo:", jogo)
                if jogo == "Game":
                    agente.q("reset_agente")
                jogo_ant = jogo
            if status and status[3] != estado_ant:
                x, y, d, estado_ant, pontos, energia = status
                print(f"Estado do drone: {estado_ant} em ({x},{y}) E={energia} P={pontos} (ultima acao: {acao})")

            if jogo == "Game" and status and status[3] == "game":
                if obs is not None:
                    x, y, d, _, pontos, energia = status
                    acao = agente.decide(x, y, d, energia, obs)
                    print(f"[{srv.tempo:>3}s] ({x:>2},{y:>2}) {d:<5} E={energia:<3} P={pontos:<6} {obs} -> {acao}")
                    if acao == "pegar":
                        srv.envia("say;nom nom nom")
                    if acao in COMANDO:
                        srv.envia(COMANDO[acao])
                    srv.envia("q", "o")
                    pedido = time.time()
                elif time.time() - pedido > 1:
                    if time.time() - srv.ultima_obs > 5:
                        srv.pendentes = 0
                    srv.envia("q", "o")
                    pedido = time.time()
            else:
                srv.pendentes = 0
                agente.q("pausa")
                if time.time() - pedido > 1:
                    srv.envia("q")
                    pedido = time.time()

            if mapa:
                agente.atualiza_mapa()
                desenha(tela, fonte, agente, status, srv.tempo, acao)
                pygame.display.flip()
                relogio.tick(1 / TICK)
            else:
                time.sleep(TICK)
    except KeyboardInterrupt:                      # Ctrl+C encerra (unico jeito sem janela)
        pass

    srv.envia("quit")
    pygame.quit()


if __name__ == "__main__":
    main()
