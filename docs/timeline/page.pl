# page.pl <out.html> <<spec : writes one timeline page in the style of mind-1..5. Spec lines:
#  T name|title|date   H title|line   C pos|colour|emoji title|when   S big|small ...   L tag|text   P file|W,H|x,y,w,h|hi/bad/-|tagcolour|TAG
use strict; use utf8; binmode STDIN,':utf8'; my $out=shift; my($h,$body,$open,$pics,$li,$lead)=('','',0,'','','');
sub fl{ return unless $open; $body.=$lead.($li?"<ul>$li</ul>":'').($pics?"<div class=\"pics\">$pics</div>":'')."</div>\n"; ($pics,$li,$lead,$open)=('','','',0) }
while(<STDIN>){ chomp; next unless /^(\w) (.*)/; my($k,$r)=($1,$2); my @f=split /\|/,$r;
 if($k eq 'T'){ $h.="<div class=\"title\"><b>$f[0]</b> <span>· $f[1]</span></div><div class=\"pg\">$f[2]</div>\n" }
 elsif($k eq 'H'){ $h.="<div class=\"hub\"><h1>$f[0]</h1><p>$f[1]</p></div>\n" }
 elsif($k eq 'C'){ fl(); $open=1; $lead="<div class=\"card $f[0]\" style=\"--c:$f[1]\"><h2>$f[2]<span class=\"when\">$f[3]</span></h2>" }
 elsif($k eq 'S'){ $lead.='<div class="stat">'; while(@f){ my($a,$b)=splice @f,0,2; $lead.="<div><b>$a</b><small>$b</small></div>" } $lead.='</div>' }
 elsif($k eq 'L'){ $li.="<li><i>$f[0]</i><span>$f[1]</span></li>" }
 elsif($k eq 'P'){ my $c=$f[3] eq '-'?'':" $f[3]"; my $t=$f[5]?"<div class=\"tag $f[4]\">$f[5]</div>":''; my $cap=$f[6]?"<div class=\"cap\">$f[6]</div>":''; my $w=$f[7]?" style=\"flex:$f[7]\"":''; $pics.="<div class=\"tile$c\"$w data-src=\"$f[0]\" data-full=\"$f[1]\"".($f[2]?" data-crop=\"$f[2]\"":'').">$t$cap</div>" } }
fl(); open O,'>:utf8',$out; print O "<!DOCTYPE html><html><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"mm.css\"></head><body>\n$h\n$body<script src=\"crop.js\"></script><script src=\"links.js\"></script></body></html>\n";
