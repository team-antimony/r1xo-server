// Clean-room multiplayer HUD element layout & progress-bar helpers.
// SPDX-License-Identifier: AGPL-3.0-or-later

setParent( element )
{
	if ( isDefined( self.parent ) && self.parent == element )
		return;

	if ( isDefined( self.parent ) )
		self.parent removeChild( self );

	self.parent = element;
	self.parent addChild( self );

	if ( isDefined( self.point ) )
		self setPoint( self.point, self.relativePoint, self.xOffset, self.yOffset );
	else
		self setPoint( "TOPLEFT" );
}

addChild( element )
{
	if ( !isDefined( self.children ) )
		self.children = [];
	element.index = self.children.size;
	self.children[ self.children.size ] = element;
}

removeChild( element )
{
	if ( !isDefined( self.children ) )
		return;

	cleaned = [];
	for ( i = 0; i < self.children.size; i++ )
	{
		if ( isDefined( self.children[ i ] ) && self.children[ i ] != element )
		{
			self.children[ i ].index = cleaned.size;
			cleaned[ cleaned.size ] = self.children[ i ];
		}
	}
	self.children = cleaned;
}

updateChildren()
{
	if ( !isDefined( self.children ) )
		return;

	for ( i = 0; i < self.children.size; i++ )
	{
		child = self.children[ i ];
		if ( isDefined( child ) && isDefined( child.point ) )
			child setPoint( child.point, child.relativePoint, child.xOffset, child.yOffset );
	}
}

setPoint( point, relativePoint, xOffset, yOffset, moveTime )
{
	if ( !isDefined( moveTime ) )
		moveTime = 0;

	element = self.parent;
	if ( !isDefined( element ) )
		element = level.uiParent;

	if ( moveTime > 0 )
		self moveOverTime( moveTime );

	if ( !isDefined( xOffset ) )
		xOffset = 0;
	self.xOffset = xOffset;

	if ( !isDefined( yOffset ) )
		yOffset = 0;
	self.yOffset = yOffset;

	self.point = point;
	self.alignX = "center";
	self.alignY = "middle";

	if ( isSubStr( point, "TOP" ) )
		self.alignY = "top";
	if ( isSubStr( point, "BOTTOM" ) )
		self.alignY = "bottom";
	if ( isSubStr( point, "LEFT" ) )
		self.alignX = "left";
	if ( isSubStr( point, "RIGHT" ) )
		self.alignX = "right";

	if ( !isDefined( relativePoint ) )
		relativePoint = point;
	self.relativePoint = relativePoint;

	relativeX = "center";
	relativeY = "middle";
	if ( isSubStr( relativePoint, "TOP" ) )
		relativeY = "top";
	if ( isSubStr( relativePoint, "BOTTOM" ) )
		relativeY = "bottom";
	if ( isSubStr( relativePoint, "LEFT" ) )
		relativeX = "left";
	if ( isSubStr( relativePoint, "RIGHT" ) )
		relativeX = "right";

	if ( element == level.uiParent )
	{
		self.horzAlign = relativeX;
		self.vertAlign = relativeY;
	}
	else
	{
		self.horzAlign = element.horzAlign;
		self.vertAlign = element.vertAlign;
	}

	xFactor = 0;
	if ( relativeX == "left" )
		xFactor = -1;
	else if ( relativeX == "right" )
		xFactor = 1;

	yFactor = 0;
	if ( relativeY == "top" )
		yFactor = -1;
	else if ( relativeY == "bottom" )
		yFactor = 1;

	if ( element == level.uiParent )
	{
		self.x = xOffset;
		self.y = yOffset;
	}
	else
	{
		eWidth = 0;
		if ( isDefined( element.width ) )
			eWidth = element.width;
		eHeight = 0;
		if ( isDefined( element.height ) )
			eHeight = element.height;

		self.x = element.x + ( eWidth * 0.5 * xFactor ) + xOffset;
		self.y = element.y + ( eHeight * 0.5 * yFactor ) + yOffset;
	}

	self updateChildren();
}

createFontString( font, fontScale )
{
	elem = newClientHudElem( self );
	elem.elemType = "font";
	elem.font = font;
	elem.fontscale = fontScale;
	elem.baseFontScale = fontScale;
	elem.x = 0;
	elem.y = 0;
	elem.width = 0;
	elem.height = int( level.fontHeight * fontScale );
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;
	return elem;
}

createServerFontString( font, fontScale, team )
{
	if ( isDefined( team ) )
		elem = newTeamHudElem( team );
	else
		elem = newHudElem();

	elem.elemType = "font";
	elem.font = font;
	elem.fontscale = fontScale;
	elem.baseFontScale = fontScale;
	elem.x = 0;
	elem.y = 0;
	elem.width = 0;
	elem.height = int( level.fontHeight * fontScale );
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;
	return elem;
}

createTimer( font, fontScale )
{
	elem = newClientHudElem( self );
	elem.elemType = "timer";
	elem.font = font;
	elem.fontscale = fontScale;
	elem.x = 0;
	elem.y = 0;
	elem.width = 0;
	elem.height = int( level.fontHeight * fontScale );
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;
	return elem;
}

createServerTimer( font, fontScale, team )
{
	if ( isDefined( team ) )
		elem = newTeamHudElem( team );
	else
		elem = newHudElem();

	elem.elemType = "timer";
	elem.font = font;
	elem.fontscale = fontScale;
	elem.x = 0;
	elem.y = 0;
	elem.width = 0;
	elem.height = int( level.fontHeight * fontScale );
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;
	return elem;
}

createIcon( shader, width, height )
{
	elem = newClientHudElem( self );
	elem.elemType = "icon";
	elem.x = 0;
	elem.y = 0;
	elem.width = width;
	elem.height = height;
	elem.baseWidth = width;
	elem.baseHeight = height;
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;

	if ( isDefined( shader ) )
		elem setShader( shader, width, height );

	return elem;
}

createServerIcon( shader, width, height, team )
{
	if ( isDefined( team ) )
		elem = newTeamHudElem( team );
	else
		elem = newHudElem();

	elem.elemType = "icon";
	elem.x = 0;
	elem.y = 0;
	elem.width = width;
	elem.height = height;
	elem.baseWidth = width;
	elem.baseHeight = height;
	elem.xOffset = 0;
	elem.yOffset = 0;
	elem.children = [];
	elem setParent( level.uiParent );
	elem.hidden = false;

	if ( isDefined( shader ) )
		elem setShader( shader, width, height );

	return elem;
}

createBar( color, width, height, flashFrac )
{
	barElem = newClientHudElem( self );
	barElem.x = 0;
	barElem.y = 0;
	barElem.frac = 0;
	barElem.color = color;
	barElem.sort = -2;
	barElem.shader = "progress_bar_fill";
	barElem setShader( "progress_bar_fill", 1, height );
	barElem.hidden = false;
	barElem.children = [];

	barElemBG = newClientHudElem( self );
	barElemBG.elemType = "bar";
	barElemBG.width = width;
	barElemBG.height = height;
	barElemBG.xOffset = 0;
	barElemBG.yOffset = 0;
	barElemBG.bar = barElem;
	barElemBG.children = [];
	barElemBG.sort = -3;
	barElemBG.color = ( 0, 0, 0 );
	barElemBG.alpha = 0.5;
	barElemBG setParent( level.uiParent );
	barElemBG setShader( "progress_bar_bg", width + 4, height + 4 );
	barElemBG.hidden = false;

	barElem setParent( barElemBG );
	barElem setPoint( "LEFT", "LEFT", 2, 0 );

	return barElemBG;
}

createPrimaryProgressBar( yOffset )
{
	if ( !isDefined( yOffset ) )
		yOffset = 0;
	bar = createBar( ( 1, 1, 1 ), level.primaryProgressBarWidth, level.primaryProgressBarHeight );
	bar setPoint( "CENTER", undefined, level.primaryProgressBarX, level.primaryProgressBarY + yOffset );
	return bar;
}

createPrimaryProgressBarText( yOffset )
{
	if ( !isDefined( yOffset ) )
		yOffset = 0;
	text = createFontString( "default", level.primaryProgressBarFontSize );
	text setPoint( "CENTER", undefined, level.primaryProgressBarTextX, level.primaryProgressBarTextY + yOffset );
	text.sort = -1;
	return text;
}

updateBar( barFrac, rateOfChange )
{
	if ( !isDefined( self.bar ) )
		return;

	if ( barFrac < 0 )
		barFrac = 0;
	else if ( barFrac > 1 )
		barFrac = 1;

	self.bar.frac = barFrac;
	barWidth = int( self.width * barFrac + 0.5 );
	if ( barWidth == 0 )
		barWidth = 1;

	self.bar setShader( self.bar.shader, barWidth, self.height );

	if ( isDefined( rateOfChange ) && rateOfChange != 0 )
	{
		if ( rateOfChange > 0 )
			self.bar scaleOverTime( ( 1 - barFrac ) / rateOfChange, self.width, self.height );
		else
			self.bar scaleOverTime( barFrac / ( 0 - rateOfChange ), 1, self.height );
	}
}

hideElem()
{
	if ( isDefined( self.hidden ) && self.hidden )
		return;

	self.hidden = true;
	if ( self.alpha != 0 )
		self.alpha = 0;

	if ( isDefined( self.bar ) )
		self.bar.alpha = 0;
}

showElem()
{
	if ( !isDefined( self.hidden ) || !self.hidden )
		return;

	self.hidden = false;
	if ( self.alpha != 1 )
		self.alpha = 1;

	if ( isDefined( self.bar ) )
		self.bar.alpha = 1;
}

destroyElem()
{
	if ( isDefined( self.children ) )
	{
		for ( i = 0; i < self.children.size; i++ )
		{
			if ( isDefined( self.children[ i ] ) )
				self.children[ i ] setParent( self.parent );
		}
	}

	if ( isDefined( self.elemType ) && self.elemType == "bar" && isDefined( self.bar ) )
		self.bar destroy();

	if ( isDefined( self.parent ) )
		self.parent removeChild( self );

	self destroy();
}
