# INF1771 Desafio dos Drones com agente lógico (Prolog + Python)

Nome do drone: Little Priest

O agente segue a mesma estrutura do agente do Wumpus. O `agente.pl` cuida da memória, da inferência, da decisão e do planejamento por BFS. O `drone.py` conecta no servidor, repassa ao Prolog o status e as observações, envia a ação escolhida, mostra o log das ações no terminal e opcionalmente desenha o que o agente sabe do mapa.

```bash
python drone.py                          # só log no terminal (Ctrl+C encerra); servidor em HOST, no topo do drone.py
python drone.py --mapa                   # log + janela com o mapa conhecido pelo agent
```

Requisitos: mesma coisa do Wumpus (SWI-Prolog, pyswip e pygame). 
O cliente do devkit serviu de base para o `drone.py`, mas não foi utilizado para simplificar a minha implementação da interface. Tá funcinando igual, confia.

## Regras (vence a primeira que se aplica)

1. Seguir o plano em andamento (rajada ou fuga).
2. Combate, quando há outro drone na mira (`enemy#1`), por perto (`steps`) ou atirando (`damage`):
   - com vida acima de 50, dispara 3 tiros para onde está olhando, sem virar. Repete enquanto houver inimigo na mira; sem mira, dá uma rajada por encontro;
   - com vida até 50, foge para uma casa diagonal segura, de preferência não explorada: anda para frente ou de ré, gira para o lado seguro e anda.
3. Pegar o item: luz azul ou fraca sempre; luz vermelha (powerup) só com energia abaixo de 100.
4. Ir por casas seguras até um objetivo: um powerup, se a energia estiver em 50 ou menos; senão, o ouro conhecido mais próximo que esteja disponível; senão, uma casa não visitada; senão, um powerup que já possa ter reaparecido. O agente guarda para sempre onde viu cada ouro. Um ouro está disponível se nunca foi pego ou se sumiu há pelo menos 15 s (`respawn(15)` no `agente.pl`).
5. Se não houver nada seguro a fazer, esperar.

Uma casa é segura quando já foi visitada ou quando um vizinho visitado prova que ela não tem poço (o vizinho não sentiu brisa) nem teletransporte (o vizinho não viu flash). O agente nunca entra em casa incerta. Paredes são aprendidas pelo `blocked`. Quando um movimento leva o drone para longe do destino, o destino fica marcado como teletransporte.

## Interface (Mapa de visualização da memória do agente)

| Cor | Casa |
|---|---|
| areia | visitada |
| verde | segura, ainda não visitada |
| vermelho escuro / preto | poço possível / certo |
| roxo escuro / roxo | teletransporte possível / certo |
| cinza | parede |
| círculo amarelo / vermelho | tesouro / powerup |
