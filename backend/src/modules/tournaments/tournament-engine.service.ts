import { Pool, type PoolClient } from "pg";
import { TournamentError } from "./tournament.service";

type Player = { user_id: string; seed: number | null; registered_at: Date };
type Pair = { white: string; black: string | null; bye?: boolean };

const START_FEN = "rnbqkbnr/pppppppp/8/8/8/8/PPPPPPPP/RNBQKBNR w KQkq - 0 1";

function nextPowerOfTwo(value: number): number {
  let size = 1;
  while (size < value) size *= 2;
  return size;
}

function swissPairs(players: Player[], played: Set<string>, scores: Map<string, number>, colorBalance: Map<string, number>): Pair[] {
  const remaining = [...players].sort((a,b) =>
    (scores.get(b.user_id) ?? 0) - (scores.get(a.user_id) ?? 0) ||
    (a.seed ?? Number.MAX_SAFE_INTEGER) - (b.seed ?? Number.MAX_SAFE_INTEGER) ||
    a.registered_at.getTime() - b.registered_at.getTime());
  const pairs: Pair[] = [];
  if (remaining.length % 2 === 1) {
    const byeIndex = [...remaining].reverse().findIndex(p => !played.has("bye:"+p.user_id));
    const index = byeIndex < 0 ? remaining.length - 1 : remaining.length - 1 - byeIndex;
    const [bye] = remaining.splice(index,1);
    pairs.push({white:bye.user_id,black:null,bye:true});
  }
  while (remaining.length > 1) {
    const first = remaining.shift()!;
    let bestIndex = -1;
    let bestCost = Number.POSITIVE_INFINITY;
    for (let i=0;i<remaining.length;i++) {
      const candidate = remaining[i];
      const key = [first.user_id,candidate.user_id].sort().join(":");
      const rematchPenalty = played.has(key) ? 1_000_000 : 0;
      const scoreGap = Math.abs((scores.get(first.user_id) ?? 0)-(scores.get(candidate.user_id) ?? 0));
      const cost = rematchPenalty + scoreGap * 100 + i;
      if (cost < bestCost) { bestCost=cost; bestIndex=i; }
    }
    const opponent = remaining.splice(bestIndex,1)[0];
    const firstBalance = colorBalance.get(first.user_id) ?? 0;
    const opponentBalance = colorBalance.get(opponent.user_id) ?? 0;
    const firstWhiteCost = Math.abs(firstBalance + 1) + Math.abs(opponentBalance - 1);
    const opponentWhiteCost = Math.abs(firstBalance - 1) + Math.abs(opponentBalance + 1);
    pairs.push(firstWhiteCost <= opponentWhiteCost
      ? {white:first.user_id,black:opponent.user_id}
      : {white:opponent.user_id,black:first.user_id});
  }
  return pairs;
}

export class TournamentEngineService {
  constructor(private readonly pool: Pool) {}

  async generateNextRound(adminId: string, tournamentId: string) {
    const client = await this.pool.connect();
    try {
      await client.query("BEGIN");
      const locked = await client.query(
        "SELECT id,format,status,max_players,initial_time_ms,increment_ms FROM chess_tournaments WHERE id=$1 FOR UPDATE",
        [tournamentId]);
      const tournament = locked.rows[0];
      if (!tournament) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
      if (tournament.status !== "in_progress") throw new TournamentError("TOURNAMENT_NOT_STARTED","Start the tournament before generating a round.");
      const latest = await client.query(
        "SELECT id,round_number,status FROM chess_tournament_rounds WHERE tournament_id=$1 ORDER BY round_number DESC LIMIT 1",
        [tournamentId]);
      if (latest.rows[0]?.status !== "completed") {
        if (latest.rows[0]) throw new TournamentError("ROUND_INCOMPLETE","Complete every pairing in the current round first.");
      }
      const playersResult = await client.query<Player>(
        "SELECT user_id,seed,registered_at FROM chess_tournament_players WHERE tournament_id=$1 AND status IN ('registered','checked_in') ORDER BY seed NULLS LAST,registered_at,user_id",
        [tournamentId]);
      const players = playersResult.rows;
      if (players.length < 2) throw new TournamentError("NOT_ENOUGH_PLAYERS","At least two eligible players are required.");
      const roundNumber = Number(latest.rows[0]?.round_number ?? 0) + 1;
      let pairs: Pair[] = [];
      if (tournament.format === "swiss") {
        const maxRounds = Math.min(9,Math.max(3,Math.ceil(Math.log2(Number(tournament.max_players)))));
        if (roundNumber > maxRounds) throw new TournamentError("TOURNAMENT_ROUNDS_COMPLETE","The planned Swiss rounds are complete.");
        const prior = await client.query(
          `SELECT p.white_user_id,p.black_user_id,p.bye_user_id,p.game_id,r.winner_user_id,r.outcome
           FROM chess_tournament_pairings p JOIN chess_tournament_rounds tr ON tr.id=p.round_id
           LEFT JOIN chess_game_results r ON r.game_id=p.game_id
           WHERE tr.tournament_id=$1 AND tr.round_number<$2`,[tournamentId,roundNumber]);
        const scores = new Map(players.map(p=>[p.user_id,0]));
        const played = new Set<string>();
        const colors = new Map(players.map(p=>[p.user_id,0]));
        for (const row of prior.rows) {
          if (row.bye_user_id) {
            scores.set(row.bye_user_id,(scores.get(row.bye_user_id)??0)+1);
            played.add("bye:"+row.bye_user_id);
            continue;
          }
          if (!row.black_user_id) continue;
          const key=[row.white_user_id,row.black_user_id].sort().join(":");
          played.add(key);
          colors.set(row.white_user_id,(colors.get(row.white_user_id)??0)+1);
          colors.set(row.black_user_id,(colors.get(row.black_user_id)??0)-1);
          if (row.outcome === "draw") {
            scores.set(row.white_user_id,(scores.get(row.white_user_id)??0)+0.5);
            scores.set(row.black_user_id,(scores.get(row.black_user_id)??0)+0.5);
          } else if (row.winner_user_id) {
            scores.set(row.winner_user_id,(scores.get(row.winner_user_id)??0)+1);
          }
        }
        pairs=swissPairs(players,played,scores,colors);
      } else {
        if (roundNumber === 1) {
          const ordered=[...players].sort((a,b)=>(a.seed??Number.MAX_SAFE_INTEGER)-(b.seed??Number.MAX_SAFE_INTEGER)||a.registered_at.getTime()-b.registered_at.getTime());
          const bracketSize=nextPowerOfTwo(ordered.length);
          const byes=bracketSize-ordered.length;
          for (const player of ordered.slice(0,byes)) pairs.push({white:player.user_id,black:null,bye:true});
          const entrants=ordered.slice(byes);
          for(let i=0;i<entrants.length/2;i++) pairs.push({white:entrants[i].user_id,black:entrants[entrants.length-1-i].user_id});
        } else {
          const prior=await client.query(
            `SELECT p.white_user_id,p.black_user_id,p.bye_user_id,r.winner_user_id,r.outcome
             FROM chess_tournament_pairings p JOIN chess_tournament_rounds tr ON tr.id=p.round_id
             LEFT JOIN chess_game_results r ON r.game_id=p.game_id
             WHERE tr.tournament_id=$1 AND tr.round_number=$2`,[tournamentId,roundNumber-1]);
          const winners:string[]=[];
          for(const row of prior.rows){
            if(row.bye_user_id) winners.push(row.bye_user_id);
            else if(row.winner_user_id) winners.push(row.winner_user_id);
            else throw new TournamentError("KNOCKOUT_RESULT_REQUIRED","Every knockout match must have a decisive winner before the next round.");
          }
          if(winners.length<2) throw new TournamentError("TOURNAMENT_COMPLETE","The knockout tournament has a champion.");
          const seedMap=new Map(players.map(p=>[p.user_id,p.seed??Number.MAX_SAFE_INTEGER]));
          winners.sort((a,b)=>(seedMap.get(a)??Number.MAX_SAFE_INTEGER)-(seedMap.get(b)??Number.MAX_SAFE_INTEGER));
          for(let i=0;i<winners.length/2;i++) pairs.push({white:winners[i],black:winners[winners.length-1-i]});
          if(winners.length%2===1) pairs.push({white:winners[Math.floor(winners.length/2)],black:null,bye:true});
        }
      }
      if (!pairs.length) throw new TournamentError("NO_PAIRINGS","No pairings could be generated.");
      const round=await client.query(
        "INSERT INTO chess_tournament_rounds(tournament_id,round_number,status) VALUES($1,$2,'in_progress') RETURNING id,round_number,status,created_at",
        [tournamentId,roundNumber]);
      const roundId=round.rows[0].id;
      const created=[];
      for(let i=0;i<pairs.length;i++){
        const pair=pairs[i];
        let gameId:string|null=null;
        if(!pair.bye && pair.black){
          const game=await client.query(
            `INSERT INTO chess_games(status,initial_time_ms,increment_ms,white_remaining_ms,black_remaining_ms,active_color,clock_started_at,current_fen,version)
             VALUES('active',$1,$2,$1,$1,'w',now(),$3,1) RETURNING id`,
            [tournament.initial_time_ms,tournament.increment_ms,START_FEN]);
          gameId=game.rows[0].id;
          await client.query(
            "INSERT INTO chess_game_players(game_id,user_id,color) VALUES($1,$2,'w'),($1,$3,'b')",
            [gameId,pair.white,pair.black]);
          await client.query(
            "INSERT INTO chess_game_events(game_id,event_type,game_version,payload) VALUES($1,'game_created',1,$2::jsonb)",
            [gameId,JSON.stringify({source:"tournament",tournamentId,roundNumber,boardNumber:i+1})]);
        }
        const inserted=await client.query(
          `INSERT INTO chess_tournament_pairings(round_id,board_number,white_user_id,black_user_id,bye_user_id,game_id,status)
           VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id,board_number,white_user_id,black_user_id,bye_user_id,game_id,status`,
          [roundId,i+1,pair.white,pair.black,pair.bye?pair.white:null,gameId,pair.bye?"completed":"in_progress"]);
        if(pair.bye) await client.query("UPDATE chess_tournament_players SET status='checked_in' WHERE tournament_id=$1 AND user_id=$2",[tournamentId,pair.white]);
        created.push(inserted.rows[0]);
      }
      if(pairs.every(p=>p.bye)) await client.query("UPDATE chess_tournament_rounds SET status='completed',completed_at=now() WHERE id=$1",[roundId]);
      await client.query(
        "INSERT INTO tournament_admin_audit(tournament_id,admin_user_id,action,details) VALUES($1,$2,'round_generated',$3::jsonb)",
        [tournamentId,adminId,JSON.stringify({roundNumber,pairings:created.length,format:tournament.format})]);
      await client.query("COMMIT");
      return {round:round.rows[0],pairings:created};
    } catch(error) { await client.query("ROLLBACK"); throw error; }
    finally { client.release(); }
  }

  async listRounds(tournamentId: string) {
    const exists=await this.pool.query("SELECT id FROM chess_tournaments WHERE id=$1",[tournamentId]);
    if(!exists.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
    const result=await this.pool.query(
      `SELECT r.id,r.round_number,r.status,r.created_at,r.completed_at,
         p.id AS pairing_id,p.board_number,p.white_user_id,p.black_user_id,p.bye_user_id,p.game_id,p.status AS pairing_status,
         w.username_normalized AS white_username,w.display_name AS white_display_name,
         b.username_normalized AS black_username,b.display_name AS black_display_name,
         gr.outcome,gr.winner_user_id
       FROM chess_tournament_rounds r JOIN chess_tournament_pairings p ON p.round_id=r.id
       LEFT JOIN app_users w ON w.id=p.white_user_id LEFT JOIN app_users b ON b.id=p.black_user_id
       LEFT JOIN chess_game_results gr ON gr.game_id=p.game_id
       WHERE r.tournament_id=$1 ORDER BY r.round_number,p.board_number`,[tournamentId]);
    const rounds=new Map<string,any>();
    for(const row of result.rows){
      if(!rounds.has(row.id)) rounds.set(row.id,{id:row.id,roundNumber:row.round_number,status:row.status,createdAt:row.created_at,completedAt:row.completed_at,pairings:[]});
      rounds.get(row.id).pairings.push({
        id:row.pairing_id,boardNumber:row.board_number,
        white:{userId:row.white_user_id,username:row.white_username,displayName:row.white_display_name??row.white_username},
        black:row.black_user_id?{userId:row.black_user_id,username:row.black_username,displayName:row.black_display_name??row.black_username}:null,
        bye:!!row.bye_user_id,gameId:row.game_id,status:row.pairing_status,outcome:row.outcome,winnerUserId:row.winner_user_id,
      });
    }
    return [...rounds.values()];
  }

  async standings(tournamentId: string) {
    const tournament=await this.pool.query("SELECT format FROM chess_tournaments WHERE id=$1",[tournamentId]);
    if(!tournament.rows[0]) throw new TournamentError("TOURNAMENT_NOT_FOUND","Tournament was not found.");
    const players=await this.pool.query(
      `SELECT p.user_id,p.seed,p.status,p.registered_at,u.username_normalized AS username,u.display_name
       FROM chess_tournament_players p JOIN app_users u ON u.id=p.user_id
       WHERE p.tournament_id=$1 ORDER BY p.seed NULLS LAST,p.registered_at`,[tournamentId]);
    const games=await this.pool.query(
      `SELECT p.white_user_id,p.black_user_id,p.bye_user_id,r.outcome,r.winner_user_id
       FROM chess_tournament_pairings p JOIN chess_tournament_rounds tr ON tr.id=p.round_id
       LEFT JOIN chess_game_results r ON r.game_id=p.game_id WHERE tr.tournament_id=$1`,[tournamentId]);
    const stats=new Map(players.rows.map(p=>[p.user_id,{points:0,wins:0,draws:0,losses:0,played:0,byes:0}]));
    for(const game of games.rows){
      if(game.bye_user_id){const s=stats.get(game.bye_user_id);if(s){s.points+=1;s.byes++;}continue;}
      if(!game.outcome) continue;
      const white=stats.get(game.white_user_id),black=stats.get(game.black_user_id);
      if(!white||!black) continue;
      white.played++;black.played++;
      if(game.outcome==="draw"){white.points+=0.5;black.points+=0.5;white.draws++;black.draws++;}
      else if(game.winner_user_id===game.white_user_id){white.points++;white.wins++;black.losses++;}
      else {black.points++;black.wins++;white.losses++;}
    }
    return players.rows.map(p=>({...p,...stats.get(p.user_id)!})).sort((a,b)=>
      tournament.rows[0].format==="swiss"
        ? b.points-a.points||b.wins-a.wins||(a.seed??999999)-(b.seed??999999)
        : b.wins-a.wins||a.losses-b.losses||(a.seed??999999)-(b.seed??999999));
  }

  async refreshRoundCompletion(gameId: string) {
    await this.pool.query(
      `UPDATE chess_tournament_pairings SET status='completed'
       WHERE game_id=$1 AND EXISTS(SELECT 1 FROM chess_game_results WHERE game_id=$1)`,[gameId]);
    await this.pool.query(
      `UPDATE chess_tournament_rounds r SET status='completed',completed_at=now()
       WHERE r.status='in_progress' AND NOT EXISTS(
         SELECT 1 FROM chess_tournament_pairings p WHERE p.round_id=r.id AND p.status<>'completed')`);
  }
}
