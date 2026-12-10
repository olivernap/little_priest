%% Desafio dos Drones (INF1771) - agente logico, na mesma estrutura do agente do Wumpus:
%%   1. percepcao -> memoria   2. inferencia   3. decisao (acao-valor)   4. planejamento (BFS)
%% A interface (drone.py) chama executa_acao/6 a cada ciclo com o status e as observacoes do servidor.

:- dynamic posicao/3, energia/1, obs/1, ultima/1,
           visitei/2, sentiu/3, parede/2, perigo/3, item/3, vazio_desde/3,
           destino/2, anterior/2, plano/2, rajada_feita/0, pai/3.

map_size(59, 34).   % matriz do enunciado: coordenadas 0..58 x 0..33, y cresce para o sul
respawn(15).        % segundos ate um item coletado reaparecer no mesmo lugar

reset_agente :-
    forall(member(F, [posicao(_,_,_), energia(_), obs(_), ultima(_), visitei(_,_), sentiu(_,_,_),
                      parede(_,_), perigo(_,_,_), item(_,_,_), vazio_desde(_,_,_)]), retractall(F)),
    pausa, assert(energia(100)).

% fora do jogo (morto, Ready, GameOver): esquece o que dependia do ultimo movimento
pausa :- forall(member(F, [destino(_,_), anterior(_,_), plano(_,_), rajada_feita]), retractall(F)).

:- initialization(reset_agente).

lembra(F) :- F, ! ; assert(F).


%% 1. Percepcao -> memoria

percebe(X, Y, Dir, E, Obs) :-
    retractall(obs(_)), forall(member(O, Obs), assert(obs(O))),
    resultado_movimento(X, Y),
    retractall(posicao(_,_,_)), assert(posicao(X, Y, Dir)),
    retractall(energia(_)), assert(energia(E)),
    ( obs(blocked) -> retractall(plano(_, _)) ; true ),      % o plano supunha o movimento: descarta
    ( ameaca -> true ; retractall(rajada_feita) ),            % fim do encontro: libera nova rajada
    luzes(X, Y),
    ( visitei(X, Y) -> true
    ; assert(visitei(X, Y)), forall((member(P, [breeze, flash]), obs(P)), assert(sentiu(X, Y, P))) ).

% compara onde o drone esta com onde o ultimo movimento deveria te-lo levado
resultado_movimento(X, Y) :-
    retract(destino(DX, DY)), retract(anterior(AX, AY)), !,
    (   X-Y == DX-DY -> true
    ;   X-Y == AX-AY -> ( obs(blocked), \+ obs(steps) -> lembra(parede(DX, DY)) ; true )  % com inimigo perto, quem bloqueou pode ter sido ele
    ;   lembra(perigo(DX, DY, teleporte))                                                    % acordou longe: o destino teletransporta
    ).
resultado_movimento(_, _).

% luz no chao: lembra o item para sempre (os itens reaparecem no mesmo lugar)
luz(bluelight, tesouro).
luz(weaklight, tesouro).   % luz fraca: item incerto, vale a tentativa
luz(redlight, powerup).

luzes(X, Y) :-
    (   luz(L, Tipo), obs(L) -> lembra(item(X, Y, Tipo)), retractall(vazio_desde(X, Y, _))
    ;   item(X, Y, _) -> retractall(vazio_desde(X, Y, _)), get_time(Agora), assert(vazio_desde(X, Y, Agora))  % sumiu: dispara o timer
    ;   true ).


%% 2. Inferencia

delta(north, 0, -1). delta(south, 0, 1). delta(east, 1, 0). delta(west, -1, 0).
dentro(X, Y) :- map_size(MX, MY), X >= 0, Y >= 0, X < MX, Y < MY.
adj(X-Y, X1-Y1) :- delta(_, DX, DY), X1 is X + DX, Y1 is Y + DY, dentro(X1, Y1).

% Diagnostico: um vizinho visitado que NAO sentiu P prova que C nao tem a causa de P
%   breeze -> poco | flash -> teletransporte   (inimigos sao drones que se movem: nao marcam casas)
livre(C, P) :- adj(C, V-W), visitei(V, W), \+ sentiu(V, W, P), !.

% OK(C): visitada, ou provadamente livre de poco e de teletransporte. O agente nunca arrisca.
seguro(X-Y) :- dentro(X, Y), \+ parede(X, Y), \+ perigo(X, Y, _),
               ( visitei(X, Y) -> true ; livre(X-Y, breeze), livre(X-Y, flash) ).

% Certeza: V sentiu P e so um vizinho de V ainda pode ser a causa
possivel(X-Y, P) :- \+ seguro(X-Y), \+ parede(X, Y), \+ livre(X-Y, P).
certo(C, P) :- sentiu(V, W, P), adj(V-W, C), findall(K, (adj(V-W, K), possivel(K, P)), [C]), !.


%% 3. Decisao - sistema acao-valor (aula 07.2): vence a primeira regra aplicavel

executa_acao(X, Y, Dir, E, Obs, A) :- percebe(X, Y, Dir, E, Obs), decide(A), registra(A), !.

decide(A)     :- segue_plano(A), !.
decide(A)     :- combate(A), !.
decide(pegar) :- \+ ultima(pegar), ( obs(bluelight) ; obs(weaklight) ; obs(redlight), energia(E), E < 100 ), !.
decide(A)     :- objetivo(O), ir(O, A), !.
decide(nada).                                    % nada seguro a fazer: espera sem gastar ponto

% Encontro com outro drone: na mira (enemy#N), por perto (steps) ou me acertando (damage)
inimigo_a_frente :- obs(O), sub_atom(O, 0, _, _, 'enemy#1'), !.
ameaca :- ( inimigo_a_frente ; obs(steps) ; obs(damage) ), !.

% vida > 50%: rajada de 3 tiros para onde esta olhando, sem virar
%   (repete enquanto houver inimigo na mira; sem mira, uma rajada por encontro)
combate(A) :- ameaca, energia(E), E > 50, ( inimigo_a_frente ; \+ rajada_feita ), !,
              lembra(rajada_feita), inicia(rajada, [atacar, atacar, atacar], A).
% vida <= 50%: foge para uma casa diagonal segura, preferencialmente nao explorada
combate(A) :- ameaca, energia(E), E =< 50, fuga_diagonal(Mov), inicia(fuga, [Mov, lateral], A).

% Planos de varias acoes (rajada, fuga): executa um passo por ciclo
inicia(T, [A|R], A) :- retractall(plano(_, _)), ( R == [] -> true ; assert(plano(T, R)) ).

segue_plano(A) :-
    retract(plano(T, [P|R])),
    ( T == rajada -> energia(E), E > 50 ; true ),             % vida caiu no meio da rajada: larga e foge
    ( P == lateral -> lateral(G), Passos = [G, andar] ; Passos = [P|R] ),
    inicia(T, Passos, A).

% Fuga diagonal em 2 tempos (o drone so anda nas 4 direcoes):
%  1) anda para frente ou de re, sem girar, ate uma casa segura M
%  2) em M, ja observada, gira para o lado seguro e anda: termina na diagonal da casa de origem
% Nota das laterais de M: 0 segura nao explorada, 1 segura explorada, 2 incerta (so se decide em M)
fuga_diagonal(Mov) :-
    posicao(X, Y, D),
    findall(K-Mov, ( member(Mov-Pref, [andar-0, andar_re-1]), sentido(Mov, D, D1),
                     frente(X-Y, D1, M), seguro(M),
                     findall(N, (gira(_, D, D2), frente(M, D2, T), nota(T, N)), Ns), min_list(Ns, Min),
                     ( inimigo_a_frente -> P is 1 - Pref ; P = Pref ),    % inimigo na mira: prefere sair de re
                     K is Min * 2 + P ), L),
    keysort(L, [_-Mov|_]).

lateral(Giro) :-
    posicao(X, Y, D),
    findall(N-G, (gira(G, D, D2), frente(X-Y, D2, T), seguro(T), nota(T, N)), L),
    keysort(L, [_-Giro|_]).

nota(X-Y, 0) :- seguro(X-Y), \+ visitei(X, Y), !.
nota(X-Y, 1) :- seguro(X-Y), !.
nota(X-Y, 2) :- dentro(X, Y), \+ parede(X, Y), \+ perigo(X, Y, _), \+ certo(X-Y, _).

% Objetivos em ordem de adequacao: o primeiro alcancavel vence
objetivo(recarga) :- energia(E), E =< 50.
objetivo(ouro).
objetivo(nao_visitada).
objetivo(item_pronto).

% a BFS para no primeiro alvo encontrado, entao o ouro escolhido e o disponivel mais proximo
recarga(X-Y)      :- item(X, Y, powerup), item_pronto(X-Y).
ouro(X-Y)         :- item(X, Y, tesouro), item_pronto(X-Y).
nao_visitada(X-Y) :- \+ visitei(X, Y), seguro(X-Y).
% disponivel: nunca coletado, ou sumiu ha pelo menos respawn segundos
item_pronto(X-Y)  :- item(X, Y, T), ( T == powerup -> energia(E), E < 100 ; true ),
                     ( vazio_desde(X, Y, V) -> get_time(Agora), respawn(R), Agora - V >= R ; true ).

% guarda o movimento para conferir no proximo ciclo (parede ou teletransporte)
registra(A) :-
    retractall(ultima(_)), assert(ultima(A)),
    ( posicao(X, Y, D), sentido(A, D, R) -> frente(X-Y, R, DX-DY), assert(destino(DX, DY)), assert(anterior(X, Y)) ; true ).


%% 4. Planejamento - busca em largura so por casas seguras ate o objetivo mais proximo

ir(Objetivo, Acao) :-
    posicao(X, Y, Dir),
    bfs(X-Y, Objetivo, Prox),
    frente(X-Y, D, Prox), girar(Dir, D, Acao).

bfs(X-Y, Obj, Prox) :-
    retractall(pai(_, _, _)), assert(pai(X, Y, inicio)),
    busca([X-Y|F], F, Obj, Alvo),
    primeiro_passo(Alvo, X-Y, Prox).

busca(Fila, Fim, _, _) :- Fila == Fim, !, fail.          % fila vazia: objetivo inalcancavel
busca([C|Fila], Fim, Obj, Alvo) :-
    findall(VX-VY, (adj(C, VX-VY), \+ pai(VX, VY, _), seguro(VX-VY)), Vs),
    forall(member(VX-VY, Vs), assert(pai(VX, VY, C))),
    (   member(Alvo, Vs), call(Obj, Alvo) -> true
    ;   append(Vs, Fim1, Fim), busca(Fila, Fim1, Obj, Alvo) ).

primeiro_passo(X-Y, Inicio, Prox) :- pai(X, Y, P), ( P == Inicio -> Prox = X-Y ; primeiro_passo(P, Inicio, Prox) ).

direita(north, east). direita(east, south). direita(south, west). direita(west, north).
oposto(D, O) :- direita(D, R), direita(R, O).
gira(virar_direita, D, R)  :- direita(D, R).
gira(virar_esquerda, D, L) :- direita(L, D).
sentido(andar, D, D).
sentido(andar_re, D, O) :- oposto(D, O).
frente(X-Y, D, X1-Y1) :- delta(D, DX, DY), X1 is X + DX, Y1 is Y + DY.

% casa ao lado: gira; casa atras: anda de re (economiza dois giros)
girar(D, D, andar) :- !.
girar(A, D, andar_re) :- oposto(A, D), !.
girar(A, D, Giro) :- gira(Giro, A, D), !.


%% Mapa conhecido para a interface (drone.py): um caractere por casa, linha a linha.
%% Volta numa consulta so porque o pyswip e lento por solucao.

mapa(S) :- map_size(MX, MY), X1 is MX - 1, Y1 is MY - 1,
           findall(C, (between(0, Y1, Y), between(0, X1, X), casa(X, Y, C)), Cs), atom_chars(S, Cs).

casa(X, Y, '#') :- parede(X, Y), !.
casa(X, Y, 'T') :- perigo(X, Y, _), !.                                 % teletransporte vivido
casa(X, Y, C)   :- item(X, Y, T), !, ( T == tesouro -> C = o ; C = u ).
casa(X, Y, v)   :- visitei(X, Y), !.
casa(X, Y, s)   :- seguro(X-Y), !.                                     % segura, ainda nao visitada
casa(X, Y, C)   :- member(P-Certo-Talvez, [breeze-'P'-p, flash-'T'-t]),
                   adj(X-Y, V-W), sentiu(V, W, P), possivel(X-Y, P), !,
                   ( certo(X-Y, P) -> C = Certo ; C = Talvez ).
casa(_, _, ' ').
