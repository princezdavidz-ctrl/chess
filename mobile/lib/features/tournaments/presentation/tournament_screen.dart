import 'package:flutter/material.dart';
import '../../marketplace/data/marketplace_api.dart';
import '../../chess_game/presentation/online_match_screen.dart';

String _tournamentMoney(Object? minor,Object? currencyCode){
  final code=(currencyCode??'KES').toString().toUpperCase();
  const zeroDigits={'BIF','CLP','DJF','GNF','ISK','JPY','KMF','KRW','PYG','RWF','UGX','VND','VUV','XAF','XOF','XPF'};
  const threeDigits={'BHD','IQD','JOD','KWD','LYD','OMR','TND'};
  final digits=zeroDigits.contains(code)?0:threeDigits.contains(code)?3:2;
  final factor=digits==0?1:digits==3?1000:100;
  final amount=(minor as num?)?.toDouble()??0;
  return (amount/factor).toStringAsFixed(digits)+' '+code;
}

class TournamentScreen extends StatefulWidget {
  const TournamentScreen({super.key});
  @override
  State<TournamentScreen> createState()=>_TournamentScreenState();
}
class _TournamentScreenState extends State<TournamentScreen>{
  final _api=MarketplaceApi();
  late Future<List<Map<String,dynamic>>> _future;
  @override
  void initState(){super.initState();_future=_api.tournaments();}
  Future<void> _refresh() async { final future=_api.tournaments(); setState(()=>_future=future); await future; }
  String _date(Object? value){
    final d=DateTime.tryParse(value?.toString()??'')?.toLocal();
    if(d==null)return 'Date to be announced';
    return d.day.toString()+'/'+d.month.toString()+'/'+d.year.toString()+' · '+d.hour.toString().padLeft(2,'0')+':'+d.minute.toString().padLeft(2,'0');
  }
  String _duration(Object? start,Object? end){
    final a=DateTime.tryParse(start?.toString()??'');
    final b=DateTime.tryParse(end?.toString()??'');
    if(a==null||b==null)return 'Duration not set';
    final days=(b.difference(a).inMinutes/1440).ceil();
    return days.toString()+' day'+(days==1?'':'s');
  }
  @override
  void dispose(){_api.dispose();super.dispose();}
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Tournaments'),actions:[IconButton(onPressed:_refresh,icon:const Icon(Icons.refresh))]),
    body:FutureBuilder<List<Map<String,dynamic>>>(future:_future,builder:(context,snapshot){
      if(snapshot.connectionState==ConnectionState.waiting)return const Center(child:CircularProgressIndicator());
      if(snapshot.hasError)return _StateMessage(message:snapshot.error.toString(),retry:_refresh);
      final items=snapshot.data??[];
      if(items.isEmpty)return const _StateMessage(message:'Published tournaments will appear here.');
      return RefreshIndicator(onRefresh:_refresh,child:ListView(padding:const EdgeInsets.all(16),children:[
        const Text('COMPETE WITH THE COMMUNITY',style:TextStyle(color:Color(0xFFB98B45),letterSpacing:1.4,fontWeight:FontWeight.w800,fontSize:11)),
        const SizedBox(height:8),Text('Find your next challenge.',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800)),
        const SizedBox(height:16),
        for(final t in items)Card(color:const Color(0xFF1A1E25),child:InkWell(
          onTap:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>TournamentDetailScreen(tournamentId:t['id'].toString()))),
          child:Padding(padding:const EdgeInsets.all(16),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Row(children:[const Icon(Icons.emoji_events_outlined,color:Color(0xFFB98B45)),const SizedBox(width:10),Expanded(child:Text(t['name']?.toString()??'Tournament',style:const TextStyle(fontWeight:FontWeight.w800,fontSize:17))),Text((t['status']?.toString()??'').replaceAll('_',' ').toUpperCase(),style:const TextStyle(color:Color(0xFFB98B45),fontSize:9,fontWeight:FontWeight.w800))]),
            if((t['description']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(t['description'].toString(),maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(color:Colors.white70))),
            const SizedBox(height:12),
            _Meta(icon:Icons.calendar_today,label:'Starts '+_date(t['starts_at'])),
            _Meta(icon:Icons.event_available,label:'Ends '+_date(t['ends_at'])+' · '+_duration(t['starts_at'],t['ends_at'])),
            _Meta(icon:Icons.public,label:t['visibility']=='global'?'Global tournament':'Private tournament'),
            if(t['timezone']!=null)_Meta(icon:Icons.schedule,label:'Organizer timezone · '+t['timezone'].toString()),
            _Meta(icon:Icons.confirmation_number_outlined,label:t['entry_mode']=='paid'?'Entry '+_tournamentMoney(t['entry_fee_minor'],t['currency_code']):'Free entry'),
            _Meta(icon:Icons.emoji_events_outlined,label:'Prize '+_tournamentMoney(t['prize_pool_minor'],t['currency_code'])),
            if(t['winner_name']!=null)_Meta(icon:Icons.workspace_premium,label:'Winner '+t['winner_name'].toString()+' · prize payout pending approval'),
            _Meta(icon:Icons.account_tree,label:t['format']=='swiss'?'Swiss':'Knockout'),
            _Meta(icon:Icons.people_outline,label:(t['registered_players']??0).toString()+' / '+(t['max_players']??0).toString()+' players'),
            _Meta(icon:Icons.timer_outlined,label:(((t['initial_time_ms'] as num?)?.toInt()??0)~/60000).toString()+' min + '+(((t['increment_ms'] as num?)?.toInt()??0)~/1000).toString()+'s'),
            _Meta(icon:Icons.confirmation_number_outlined,label:t['entry_mode']=='paid'?'Entry '+_tournamentMoney(t['entry_fee_minor'],t['currency_code']):'Free entry'),
            _Meta(icon:Icons.emoji_events_outlined,label:'Prize '+_tournamentMoney(t['prize_pool_minor'],t['currency_code'])),
            const SizedBox(height:10),const Align(alignment:Alignment.centerRight,child:Text('VIEW DETAILS  →',style:TextStyle(color:Color(0xFFB98B45),fontWeight:FontWeight.w800,fontSize:11))),
          ])),
        )),
      ]));
    }),
  );
}

class TournamentDetailScreen extends StatefulWidget{
  const TournamentDetailScreen({super.key,required this.tournamentId});
  final String tournamentId;
  @override
  State<TournamentDetailScreen> createState()=>_TournamentDetailScreenState();
}
class _TournamentDetailScreenState extends State<TournamentDetailScreen>{
  final _api=MarketplaceApi();
  bool _loading=true,_busy=false;
  String? _error;
  Map<String,dynamic>? _tournament;
  Map<String,dynamic> _registration={};
  List<Map<String,dynamic>> _rounds=[],_standings=[];
  String _currentUserId='';
  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    setState(()=>_loading=true);
    try{
      final values=await Future.wait<dynamic>([_api.tournament(widget.tournamentId),_api.tournamentRegistration(widget.tournamentId),_api.tournamentRounds(widget.tournamentId),_api.tournamentStandings(widget.tournamentId),_api.currentUserId()]);
      if(!mounted)return;
      setState(() { _tournament=values[0] as Map<String,dynamic>; _registration=values[1] as Map<String,dynamic>; _rounds=values[2] as List<Map<String,dynamic>>; _standings=values[3] as List<Map<String,dynamic>>; _currentUserId=values[4] as String; _loading=false; _error=null; });
    }catch(e){if(mounted)setState(() { _loading=false; _error=e.toString(); });}
  }
  Future<void> _registrationAction()async{
    setState(()=>_busy=true);
    try{
      if(_registration['registered']==true&&_registration['status']=='registered'){
        final result=await _api.withdrawFromTournament(widget.tournamentId);
        if(mounted){final refund=(result['refundedMinor'] as num?)?.toInt()??0;ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(refund>0?'Registration cancelled. '+_tournamentMoney(refund,result['currencyCode'])+' simulated credits refunded.':'Registration cancelled.')));}
      }else{
        if(_tournament?['entry_mode']=='paid'){await _api.ensureWallet((_tournament?['currency_code']??'KES').toString());}
        final result=await _api.registerForTournament(widget.tournamentId);
        if(mounted){ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(result['entryMode']=='paid'?'Entry recorded: '+_tournamentMoney(result['entryFeeMinor'],result['currencyCode'])+' · platform fee '+_tournamentMoney(result['platformFeeMinor'],result['currencyCode'])+' (simulated credits only)':'You are registered for free.')));}
      }
      await _load();
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  String _date(Object? value){
    final d=DateTime.tryParse(value?.toString()??'')?.toLocal();
    if(d==null)return 'To be announced';
    return d.day.toString()+'/'+d.month.toString()+'/'+d.year.toString()+' · '+d.hour.toString().padLeft(2,'0')+':'+d.minute.toString().padLeft(2,'0');
  }
  String _duration(Object? start,Object? end){
    final a=DateTime.tryParse(start?.toString()??'');
    final b=DateTime.tryParse(end?.toString()??'');
    if(a==null||b==null)return 'Duration not set';
    final days=(b.difference(a).inMinutes/1440).ceil();
    return days.toString()+' day'+(days==1?'':'s');
  }
  @override
  void dispose(){_api.dispose();super.dispose();}
  @override
  Widget build(BuildContext context){
    final t=_tournament;
    final status=t?['status']?.toString()??'';
    final registered=_registration['registered']==true;
    final canRegister=status=='registration_open'&&!registered;
    final canWithdraw=status=='registration_open'&&_registration['status']=='registered';
    return Scaffold(appBar:AppBar(title:const Text('Tournament details'),actions:[IconButton(onPressed:_load,icon:const Icon(Icons.refresh))]),
      body:_loading?const Center(child:CircularProgressIndicator()):_error!=null?_StateMessage(message:_error!,retry:_load):t==null?const _StateMessage(message:'Tournament unavailable'):RefreshIndicator(
        onRefresh:_load,child:ListView(padding:const EdgeInsets.all(16),children:[
          Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(color:const Color(0xFF1A1E25),borderRadius:BorderRadius.circular(16)),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text((t['format']?.toString()??'tournament').toUpperCase(),style:const TextStyle(color:Color(0xFFB98B45),fontWeight:FontWeight.w800,letterSpacing:1.3)),
            const SizedBox(height:8),Text(t['name']?.toString()??'Tournament',style:Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight:FontWeight.w800)),
            if((t['description']?.toString()??'').isNotEmpty)Padding(padding:const EdgeInsets.only(top:8),child:Text(t['description'].toString(),style:const TextStyle(color:Colors.white70))),
            const SizedBox(height:16),
            _Meta(icon:Icons.public,label:t['visibility']=='global'?'Global tournament':'Private tournament'),
            _Meta(icon:Icons.calendar_today,label:'Starts '+_date(t['starts_at'])),
            _Meta(icon:Icons.event_available,label:'Ends '+_date(t['ends_at'])),
            _Meta(icon:Icons.event_busy,label:'Registration closes '+_date(t['registration_closes_at'])),
            _Meta(icon:Icons.confirmation_number_outlined,label:t['entry_mode']=='paid'?'Entry '+_tournamentMoney(t['entry_fee_minor'],t['currency_code'])+' · simulated credits only':'Free entry'),
            _Meta(icon:Icons.emoji_events_outlined,label:'Prize '+_tournamentMoney(t['prize_pool_minor'],t['currency_code'])),
            _Meta(icon:Icons.people_outline,label:(t['registered_players']??0).toString()+' / '+(t['max_players']??0).toString()+' players'),
            _Meta(icon:Icons.timer_outlined,label:(((t['initial_time_ms'] as num?)?.toInt()??0)~/60000).toString()+' min + '+(((t['increment_ms'] as num?)?.toInt()??0)~/1000).toString()+'s'),
            if(canRegister||canWithdraw)Padding(padding:const EdgeInsets.only(top:14),child:SizedBox(width:double.infinity,child:FilledButton(onPressed:_busy?null:_registrationAction,child:_busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2)):Text(canWithdraw?'Withdraw registration':'Register for tournament')))),
            if(registered)const Padding(padding:EdgeInsets.only(top:10),child:Text('You are registered for this tournament.',style:TextStyle(color:Color(0xFF3BB273),fontWeight:FontWeight.w700))),
          ])),
          const SizedBox(height:22),const Text('ROUNDS & MATCHES',style:TextStyle(fontWeight:FontWeight.w800,fontSize:17)),
          if(_rounds.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('Pairings will appear when the organizer starts the tournament.',style:TextStyle(color:Colors.white54))),
          for(final round in _rounds)...[
            Padding(padding:const EdgeInsets.only(top:14,bottom:6),child:Text('ROUND '+round['roundNumber'].toString()+' · '+(round['status']??'').toString().toUpperCase(),style:const TextStyle(color:Color(0xFFB98B45),fontWeight:FontWeight.w800))),
            for(final p in (round['pairings'] as List<dynamic>? ?? const []).cast<Map<String,dynamic>>())_PairingTile(pairing:p,currentUserId:_currentUserId),
          ],
          const SizedBox(height:22),const Text('STANDINGS',style:TextStyle(fontWeight:FontWeight.w800,fontSize:17)),
          if(_standings.isEmpty)const Padding(padding:EdgeInsets.all(12),child:Text('Standings will appear as games finish.',style:TextStyle(color:Colors.white54))),
          for(var i=0;i<_standings.length;i++)_StandingTile(rank:i+1,player:_standings[i]),
        ]),
      ),
    );
  }
}
class _PairingTile extends StatelessWidget{
  const _PairingTile({required this.pairing,required this.currentUserId});
  final Map<String,dynamic> pairing;
  final String currentUserId;
  @override
  Widget build(BuildContext context){
    final white=pairing['white'] as Map<String,dynamic>? ?? {};
    final black=pairing['black'] as Map<String,dynamic>?;
    final gameId=pairing['gameId']?.toString();
    final isPlayer=white['userId']?.toString()==currentUserId||black?['userId']?.toString()==currentUserId;
    return Card(color:const Color(0xFF1A1E25),child:ListTile(
      leading:CircleAvatar(child:Text((pairing['boardNumber']??'-').toString())),
      title:Text((white['displayName']??'Player').toString()+(black==null?' · BYE':' vs '+(black['displayName']??'Player').toString()),style:const TextStyle(fontWeight:FontWeight.w700)),
      subtitle:Text(black==null?'Bye awarded':(pairing['outcome']?.toString()??pairing['status']?.toString()??'Scheduled').toUpperCase()),
      trailing:gameId==null?null:Icon(isPlayer?Icons.play_circle_outline:Icons.lock_outline,color:isPlayer?const Color(0xFFB98B45):Colors.white38),
      onTap:gameId==null||!isPlayer?null:()=>Navigator.push(context,MaterialPageRoute<void>(builder:(_)=>OnlineMatchScreen(gameId:gameId))),
    ));
  }
}
class _StandingTile extends StatelessWidget{
  const _StandingTile({required this.rank,required this.player});
  final int rank;final Map<String,dynamic> player;
  @override
  Widget build(BuildContext context)=>ListTile(dense:true,leading:Text('#'+rank.toString(),style:const TextStyle(color:Color(0xFFB98B45),fontWeight:FontWeight.w800)),title:Text(player['display_name']?.toString()??player['username']?.toString()??'Player'),subtitle:Text((player['wins']??0).toString()+'W · '+(player['draws']??0).toString()+'D · '+(player['losses']??0).toString()+'L'),trailing:Text((player['points']??0).toString()+' pts',style:const TextStyle(color:Color(0xFFB98B45),fontWeight:FontWeight.w800)));
}
class _Meta extends StatelessWidget{
  const _Meta({required this.icon,required this.label});
  final IconData icon;final String label;
  @override
  Widget build(BuildContext context)=>Padding(padding:const EdgeInsets.only(bottom:8),child:Row(children:[Icon(icon,size:15,color:Colors.white54),const SizedBox(width:8),Expanded(child:Text(label,style:const TextStyle(color:Colors.white70,fontSize:12)))]));
}
class _StateMessage extends StatelessWidget{
  const _StateMessage({required this.message,this.retry});
  final String message;final VoidCallback? retry;
  @override
  Widget build(BuildContext context)=>Center(child:Padding(padding:const EdgeInsets.all(24),child:Column(mainAxisSize:MainAxisSize.min,children:[const Icon(Icons.emoji_events_outlined,size:40,color:Colors.white38),const SizedBox(height:12),Text(message,textAlign:TextAlign.center,style:const TextStyle(color:Colors.white70)),if(retry!=null)...[const SizedBox(height:14),FilledButton(onPressed:retry,child:const Text('Try again'))]])));
}
